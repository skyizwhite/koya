{
  const koya = (window.koya ||= {});

  const changed = (el) => el.dispatchEvent(new Event("change", { bubbles: true }));

  const openPicker = (id, detail) => document.getElementById(id)?.dispatchEvent(new CustomEvent("openpicker", { detail }));

  const textOf = (html) => new DOMParser().parseFromString(html, "text/html").body.textContent.trim();

  const unreachable = () => document.getElementById("toast-failed")?.content.textContent.trim() ?? "";

  koya.fill = (text, values) => text.replace(/\{(\w+)\}/g, (whole, name) => (name in values ? values[name] : whole));

  const succeeded = (answer) => answer.status >= 200 && answer.status < 300;

  const reasonOf = (answer) => (answer.text === undefined ? unreachable() : textOf(answer.text));

  const drawToast = (templateId, message) => {
    const toast = document.getElementById("toast");
    const template = document.getElementById(templateId);
    if (!toast || !template) return;
    const alert = template.content.firstElementChild.cloneNode(true);
    if (message) alert.textContent = message;
    const drawn = toast.cloneNode(false);
    drawn.append(alert);
    toast.replaceWith(drawn);
  };

  document.addEventListener("fetcherr", (event) => {
    if (event.detail.swapped) return;
    drawToast("toast-failed", textOf(event.detail.text ?? ""));
  });

  let leaving = false;
  koya.leave = () => {
    leaving = true;
  };
  window.addEventListener("pageshow", (event) => {
    if (event.persisted) leaving = false;
  });

  koya.search = () => ({
    asked: null,
    ask(url, form, always) {
      const data = new URLSearchParams(new FormData(form));
      const asked = `${url}?${data}`;
      if (!always && asked === this.asked) return;
      this.asked = asked;
      this.$get(url, data);
    },
  });

  koya.back = (link, area, login, { previous }) => {
    const from = URL.parse(document.referrer);
    const ours = from?.host === location.host;
    const inside = ours && (from.pathname === area || from.pathname.startsWith(`${area}/`));
    if (!ours || from.pathname === login) sessionStorage.removeItem("koya-back");
    else if (!inside) sessionStorage.setItem("koya-back", from.pathname + from.search);
    const back = sessionStorage.getItem("koya-back");
    if (!back) return;
    link.href = back;
    link.title = previous;
    link.querySelector("span").textContent = previous;
  };

  const scrolled = new Map();

  koya.keepScroll = (el) => {
    if (scrolled.has(el.id)) el.scrollLeft = scrolled.get(el.id);
    el.addEventListener("destroy", () => scrolled.set(el.id, el.scrollLeft));
  };

  koya.reveal = (event) => {
    const el = event.target;
    const observer = new IntersectionObserver((entries) => {
      if (!entries.some((entry) => entry.isIntersecting)) return;
      observer.disconnect();
      el.dispatchEvent(new CustomEvent("revealed"));
    });
    observer.observe(el);
  };

  koya.uploader = ({ action, limit: limitBytes, limitMessage, redraw, search, ...texts }) => {
    const limit = Number(limitBytes);
    const refusedFile = (status) => status === 413 || status === 422;
    return {
      busy: false,
      sent: 0,
      total: 0,
      status: "",
      error: "",
      async upload(input) {
        if (input.type !== "file" || input.files.length === 0 || this.busy) return;
        const files = Array.from(input.files);
        input.value = "";
        this.busy = true;
        this.error = "";
        this.sent = 0;
        this.total = files.length;
        this.$refs.dialog.showModal();
        let done = 0;
        const refused = [];
        let stopped = null;
        let drawn = false;
        for (const [i, file] of files.entries()) {
          this.status = koya.fill(texts.uploading, { name: file.name, at: i + 1, total: files.length });
          if (file.size > limit) refused.push(`${file.name}: ${limitMessage}`);
          else {
            const answer = await this.$post(action, { file });
            if (succeeded(answer)) done++;
            else if (refusedFile(answer.status)) refused.push(`${file.name}: ${reasonOf(answer)}`);
            else {
              stopped = koya.fill(texts.stopped, { reason: reasonOf(answer) || koya.fill(texts.refusal, { status: answer.status }) });
              drawn = answer.swapped;
              break;
            }
          }
          this.sent = i + 1;
        }
        this.busy = false;
        const message = koya.fill(files.length === 1 ? texts.doneOfOne : texts.doneOfMany, { done, total: files.length });
        if (refused.length || stopped) {
          const reasons = [...refused, ...(stopped ? [stopped] : [])];
          this.status = message;
          this.error = reasons.join("\n");
          if (!this.$refs.dialog.open && !drawn) drawToast("toast-failed", `${message} ${reasons.join(" ")}`);
        } else {
          this.$refs.dialog.close();
          drawToast("toast-done", koya.fill(done === 1 ? texts.doneOne : texts.doneMany, { done }));
        }
        const form = search && document.getElementById(search);
        this.$get(redraw, form || undefined);
      },
    };
  };

  {
    const IDEOGRAPHIC_SPACE = "　";
    const PLACEHOLDER = "";

    const hideIdeographicSpaces = (node, delta) => {
      node.data = node.data.replaceAll(IDEOGRAPHIC_SPACE, PLACEHOLDER);
      return delta;
    };
    const showIdeographicSpaces = (_, delta) => {
      for (const op of delta.ops) op.insert = op.insert.replaceAll(PLACEHOLDER, IDEOGRAPHIC_SPACE);
      return delta;
    };
    const restore = (html) =>
      html
        .replace(/(^|[^;&])&nbsp;(?!&nbsp;)/g, "$1 ")
        .replace(/&nbsp;(?=\S)(?!&nbsp;)/g, " ");
    const BLOCK_END = /(<\/(?:p|h[1-6]|ul|ol|li|blockquote|pre|table|thead|tbody|tr|figure)>|<hr\s*\/?>)\s*/g;
    const escapeRegExp = (text) => text.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
    const ownMedia = new RegExp(`(src|href)="${escapeRegExp(location.origin)}/media/`, "g");
    const tidy = (html) =>
      html
        .replace(/<p>\s*<\/p>/g, "<p><br></p>")
        .replace(BLOCK_END, "$1\n")
        .replace(ownMedia, '$1="/media/')
        .trim();

    koya.quill = (holder, { input: inputId, label, placeholder }) => {
      const input = document.getElementById(inputId);
      const quill = new Quill(holder, {
        theme: "snow",
        placeholder,
        modules: {
          clipboard: { matchers: [[Node.TEXT_NODE, showIdeographicSpaces]] },
          toolbar: {
            container: [
              [{ header: [2, 3, 4, false] }],
              ["bold", "italic", "underline", "strike", "code"],
              ["link", "blockquote", "code-block", "image"],
              [{ list: "ordered" }, { list: "bullet" }],
              ["clean"],
            ],
            handlers: {
              image: () =>
                openPicker("media-picker", {
                  onpick: (item) => {
                    const range = quill.getSelection(true);
                    quill.insertEmbed(range.index, "image", item.url, "user");
                    quill.setSelection(range.index + 1);
                  },
                }),
            },
          },
        },
      });
      quill.root.setAttribute("role", "textbox");
      quill.root.setAttribute("aria-multiline", "true");
      quill.root.setAttribute("aria-labelledby", label);
      quill.clipboard.matchers.unshift([Node.TEXT_NODE, hideIdeographicSpaces]);
      if (input.value) quill.setContents(quill.clipboard.convert({ html: input.value, text: "" }));
      quill.history.clear();
      const empty = () =>
        quill.getContents().ops.every((op) => typeof op.insert === "string") && quill.getText().trim() === "";
      const html = () => (empty() ? "" : tidy(restore(quill.getSemanticHTML())));
      const opened = html();
      const original = input.value;
      const write = () => {
        const now = html();
        input.value = now === opened ? original : now;
        input.dispatchEvent(new Event("input", { bubbles: true }));
      };
      quill.on("text-change", write);
    };
  }

  const heldIn = (list) => Array.from(list.querySelectorAll("input"), (input) => input.value);

  const picked = (button, ids) => {
    if (ids.length) button.dispatchEvent(new CustomEvent("picked", { detail: ids }));
  };

  koya.pickReferences = (list, button, { model }, many) =>
    openPicker("reference-picker", {
      many,
      held: many ? heldIn(list) : [],
      query: { model },
      onpick: (chosen) => picked(button, many ? chosen : [chosen.id]),
    });

  koya.pickMedia = (list, button) =>
    openPicker("media-picker", {
      many: true,
      held: heldIn(list),
      onpick: (ids) => picked(button, ids),
    });

  koya.customField = (on) => ({
    on,
    add() {
      this.on = true;
      changed(this.$refs.marker);
    },
    remove() {
      this.on = false;
      changed(this.$refs.marker);
    },
  });

  koya.repeater = ({ action }) => ({
    add(select) {
      if (select.value) this.$get(action, { kind: select.value });
    },
  });

  koya.rowAdded = (row) => changed(row);

  const rowOf = (list, el) => Array.prototype.find.call(list.children, (row) => row.contains(el));

  koya.moveRow = (list, button, step) => {
    const row = rowOf(list, button);
    const other = step < 0 ? row.previousElementSibling : row.nextElementSibling;
    if (!other) return;
    if (step < 0) other.before(row);
    else other.after(row);
    button.focus();
    changed(row);
  };

  const steps = { ArrowUp: -1, ArrowLeft: -1, ArrowDown: 1, ArrowRight: 1 };

  koya.moveByKey = (list, handle, event) => {
    const step = steps[event.key];
    if (!step || event.altKey || event.ctrlKey || event.metaKey) return;
    event.preventDefault();
    koya.moveRow(list, handle, step);
  };

  koya.removeRow = (list, button) => {
    const row = rowOf(list, button);
    nagi.destroy(row);
    row.remove();
    changed(list);
  };

  const runsAcross = (list) => list.children.length > 1 && list.children[0].offsetTop === list.children[1].offsetTop;

  const moveTo = (list, dragged, target, { clientX, clientY }) => {
    const across = runsAcross(list);
    const over = rowOf(list, target);
    if (!over) {
      if (target !== list) return false;
      const last = list.lastElementChild;
      const box = last?.getBoundingClientRect();
      const beyond = box && (across ? clientX > box.right && clientY > box.top : clientY > box.bottom);
      if (beyond && last !== dragged) list.append(dragged);
      return true;
    }
    if (over === dragged) return true;
    const box = over.getBoundingClientRect();
    const before = across ? clientX < box.left + box.width / 2 : clientY < box.top + box.height / 2;
    if (before) over.before(dragged);
    else over.after(dragged);
    return true;
  };

  const followFinger = (list, row, pointerId) => {
    const listening = new AbortController();
    const on = (type, handle) =>
      document.addEventListener(type, (event) => event.pointerId === pointerId && handle(event), { signal: listening.signal });
    const drop = () => {
      listening.abort();
      row.classList.remove("opacity-50");
      changed(row);
    };
    row.classList.add("opacity-50");
    on("pointermove", (event) => moveTo(list, row, document.elementFromPoint(event.clientX, event.clientY), event));
    on("pointerup", drop);
    on("pointercancel", drop);
  };

  koya.grab = (list, handle) => {
    rowOf(list, handle).draggable = true;
  };

  koya.grabOrTouch = (list, handle, event) => {
    if (event.pointerType === "touch") followFinger(list, rowOf(list, handle), event.pointerId);
    else koya.grab(list, handle);
  };

  koya.sortable = (list) => {
    let dragged = null;
    document.addEventListener("pointerup", () => {
      if (dragged) return;
      for (const row of list.querySelectorAll(":scope > [draggable='true']")) row.draggable = false;
    });
    list.addEventListener("dragstart", (event) => {
      const row = event.target;
      if (row.parentElement !== list || !row.draggable) return;
      dragged = row;
      event.dataTransfer.effectAllowed = "move";
      event.dataTransfer.setData("text/plain", "");
      dragged.classList.add("opacity-50");
    });
    list.addEventListener("dragover", (event) => {
      if (dragged && moveTo(list, dragged, event.target, event)) event.preventDefault();
    });
    list.addEventListener("dragend", () => {
      if (!dragged) return;
      dragged.classList.remove("opacity-50");
      dragged.draggable = false;
      changed(dragged);
      dragged = null;
    });
  };

  const nameOf = (row) => row.querySelector("input[name=model]").value;

  const namesListed = async (id) => {
    try {
      const answer = await fetch(window.location.href, { method: "GET" });
      const page = new DOMParser().parseFromString(await answer.text(), "text/html");
      return Array.from(page.getElementById(id)?.children ?? [], nameOf);
    } catch {
      return [];
    }
  };

  koya.savedOrder = () => {
    let list = null;
    let saved = [];
    let saving = false;
    const rows = () => Array.from(list.children);
    const putBack = () => {
      const focused = document.activeElement;
      list.append(...saved);
      if (list.contains(focused)) focused.focus();
    };
    return {
      keep(drawn) {
        list = drawn;
        saved = rows();
      },
      async save(form) {
        if (saving) return;
        saving = true;
        let made = rows();
        while (made.some((row, at) => row !== saved[at])) {
          const answer = await this.$submit(form);
          if (!succeeded(answer)) {
            putBack();
            break;
          }
          saved = made;
          made = rows();
        }
        saving = false;
      },
      async catchUp() {
        const before = saved;
        const names = await namesListed(list.id);
        if (saving || saved !== before) return;
        const placeOf = (row) => names.indexOf(nameOf(row)) + 1 || names.length + 1;
        saved = rows().sort((a, b) => placeOf(a) - placeOf(b));
        putBack();
      },
    };
  };

  koya.picker = (dialog, { action }) => ({
    onpick: null,
    many: false,
    held: [],
    chosen: [],
    open(detail) {
      this.many = Boolean(detail.many);
      this.onpick = detail.onpick;
      this.held = detail.held ?? [];
      this.chosen = [];
      this.$get(action, detail.query ?? {});
      dialog.showModal();
    },
    has(id) {
      return this.chosen.includes(id);
    },
    taken(id) {
      return this.held.includes(id);
    },
    pick(item) {
      const id = item.id;
      if (this.many) {
        this.chosen = this.has(id) ? this.chosen.filter((chosen) => chosen !== id) : [...this.chosen, id];
        return;
      }
      dialog.close();
      this.onpick?.(item);
    },
    done() {
      dialog.close();
      this.onpick?.(this.chosen);
    },
  });

  koya.mediaField = ({ id, url, alt, name, none }) => ({
    media: { id, url, alt, name },
    choose() {
      openPicker("media-picker", { onpick: (item) => this.set(item) });
    },
    clear() {
      this.set(null);
    },
    set(item) {
      this.media = item
        ? { id: item.id, url: item.url, alt: item.alt, name: item.name }
        : { id: "", url: "", alt: "", name: none };
      changed(this.$refs.input);
    },
  });

  koya.qr = (el, { text }) => {
    if (typeof QRCode === "undefined") return;
    new QRCode(el, { text, width: 192, height: 192, correctLevel: QRCode.CorrectLevel.M });
  };

  koya.bulk = ({ ids: json }) => {
    const ids = JSON.parse(json);
    return {
      chosen: [],
      count() {
        return this.chosen.length;
      },
      picked(id) {
        return this.chosen.includes(id);
      },
      pick(id, on) {
        this.chosen = on ? [...this.chosen, id] : this.chosen.filter((chosen) => chosen !== id);
      },
      all() {
        return ids.length > 0 && this.chosen.length === ids.length;
      },
      partly() {
        return this.chosen.length > 0 && this.chosen.length < ids.length;
      },
      pickAll(on) {
        this.chosen = on ? [...ids] : [];
      },
    };
  };

  const unsavedEdits = new Map();
  const forgetGone = () => unsavedEdits.forEach((_, editor) => editor.isConnected || unsavedEdits.delete(editor));
  const anyUnsaved = () => {
    forgetGone();
    return [...unsavedEdits.values()].some((unsaved) => unsaved());
  };

  window.addEventListener("beforeunload", (event) => {
    if (!leaving && anyUnsaved()) event.preventDefault();
  });

  koya.mayLeave = ({ question }) => !anyUnsaved() || window.confirm(question);

  koya.closeDialogs = () => {
    for (const dialog of document.querySelectorAll("dialog[open]")) dialog.close();
  };

  koya.closing = (el) => () => el.closest("dialog").close();

  koya.settling = (select) => (answer) => {
    const options = Array.from(select.options);
    if (succeeded(answer)) for (const option of options) option.defaultSelected = option.selected;
    else for (const option of options) if (option.defaultSelected) option.selected = true;
  };

  koya.editor = (el, unsaved) => {
    const form = el.querySelector("#editor-form");
    const snapshot = () => new URLSearchParams(new FormData(form)).toString();
    const drawn = snapshot();
    let current = drawn;
    forgetGone();
    unsavedEdits.set(el, () => unsaved || current !== drawn);
    return {
      current: drawn,
      unfolded: false,
      track() {
        this.current = snapshot();
        current = this.current;
      },
      unchanged() {
        return !unsaved && this.current === drawn;
      },
    };
  };

  koya.phrase = ({ phrase }) => ({
    typed: "",
    confirmed() {
      return this.typed === phrase;
    },
    reset() {
      this.typed = "";
      if (this.$refs.error) this.$refs.error.textContent = "";
    },
  });

  koya.fitContent = (frame) => {
    const fit = () => {
      const doc = frame.contentDocument;
      if (doc && doc.body) frame.style.height = `${Math.ceil(doc.body.getBoundingClientRect().height)}px`;
    };
    const track = () => {
      const doc = frame.contentDocument;
      if (doc && doc.body) new ResizeObserver(fit).observe(doc.body);
    };
    frame.addEventListener("load", track);
    if (frame.contentDocument && frame.contentDocument.readyState === "complete") track();
  };

  koya.importer = ({ begin, next, finish, pieceBytes: piece, uploading, making, refusal }) => {
    const pieceBytes = Number(piece);
    const megabytes = (n) => `${(n / 1048576).toFixed(1)} MB`;
    return {
      busy: false,
      sent: 0,
      total: 0,
      status: "",
      error: "",
      async start() {
        const file = this.$refs.file.files[0];
        if (!file || this.busy) return;
        this.error = "";
        this.total = file.size;
        this.sent = 0;
        this.busy = true;
        let answer = await this.$post(begin);
        const id = this.$refs.id.value;
        for (let offset = 0; succeeded(answer) && offset < file.size; offset += pieceBytes) {
          this.status = koya.fill(uploading, { sent: megabytes(offset), total: megabytes(file.size) });
          answer = await this.$post(next, { id, offset, piece: file.slice(offset, offset + pieceBytes) });
          if (succeeded(answer)) this.sent = Math.min(offset + pieceBytes, file.size);
        }
        if (succeeded(answer)) {
          this.$refs.bar.removeAttribute("value");
          this.status = making;
          answer = await this.$post(finish, { id });
        }
        this.error = reasonOf(answer) || koya.fill(refusal, { status: answer.status });
        this.busy = false;
      },
    };
  };
}
