import { expect } from "../../bin/chai.js";
import { $, mount, unmount } from "./support.js";

describe("the rows of a list", () => {
  let changes;

  afterEach(unmount);

  const row = (id, inside = "") => `
    <li id="${id}" n-on-destroy="$el.dataset.gone = ''">
      <span class="grip" n-on-pointerdown="koya.grab($refs.list, $el)">${id}</span>
      <button class="up" n-on-click="koya.moveRow($refs.list, $el, -1)">Up</button>
      <button class="down" n-on-click="koya.moveRow($refs.list, $el, 1)">Down</button>
      <button class="remove" n-on-click="koya.removeRow($refs.list, $el)">Remove</button>
      ${inside}
    </li>`;

  const draw = ({ style = "", inside } = {}) => {
    mount(`<div n-scope><ul id="list" style="${style}" n-ref="list" n-on-init="koya.sortable($el)">
             ${row("a", inside)}${row("b")}${row("c")}
           </ul></div>`);
    changes = 0;
    $("#list").parentElement.addEventListener("change", () => changes++);
  };

  const order = (list = "#list") => Array.from($(list).children, ({ id }) => id).join("");

  describe("koya.moveRow", () => {
    it("moves a row a step, keeps the focus on its button, and says the list changed", () => {
      draw();
      $("#b .up").click();
      expect(order()).to.equal("bac");
      expect(document.activeElement).to.equal($("#b .up"));
      $("#b .down").click();
      $("#b .down").click();
      expect(order()).to.equal("acb");
      expect(changes).to.equal(3);
    });

    it("changes nothing past either end", () => {
      draw();
      $("#a .up").click();
      $("#c .down").click();
      expect(order()).to.equal("abc");
      expect(changes).to.equal(0);
    });
  });

  it("koya.moveByKey moves a row by the arrow keys, and leaves every other key to the browser", () => {
    mount(`<ul id="list" n-scope n-ref="list">${["a", "b", "c"]
      .map((id) => `<li id="${id}"><span tabindex="0" n-on-keydown="koya.moveByKey($refs.list, $el, e)">${id}</span></li>`)
      .join("")}</ul>`);
    const press = (key, held = {}) => {
      const event = new KeyboardEvent("keydown", { key, bubbles: true, cancelable: true, ...held });
      $("#b span").dispatchEvent(event);
      return `${order()}${event.defaultPrevented ? " taken" : ""}`;
    };
    expect(press("ArrowUp")).to.equal("bac taken");
    expect(press("ArrowDown")).to.equal("abc taken");
    expect(press("ArrowRight")).to.equal("acb taken");
    expect(press("ArrowLeft")).to.equal("abc taken");
    expect(document.activeElement).to.equal($("#b span"));
    expect(press("Tab")).to.equal("abc");
    expect(press("ArrowLeft", { altKey: true })).to.equal("abc", "the browser's Back");
  });

  it("koya.removeRow takes the row away, tears it down, and says the list changed", () => {
    draw();
    const gone = $("#b");
    $("#b .remove").click();
    expect(order()).to.equal("ac");
    expect(gone.dataset.gone).to.equal("");
    expect(changes).to.equal(1);
  });

  it("koya.rowAdded says the list changed as a row comes in", () => {
    draw();
    const added = document.createElement("li");
    added.setAttribute("n-on-init", "koya.rowAdded($el)");
    $("#list").append(added);
    nagi.init(added);
    expect(changes).to.equal(1);
  });

  describe("koya.grabOrTouch", () => {
    const pointer = (type, el, at = {}) =>
      el.dispatchEvent(new PointerEvent(type, { bubbles: true, pointerId: 7, pointerType: "touch", ...at }));

    const drawTouchable = () => {
      mount(`<ul id="list" n-scope n-ref="list">${["a", "b", "c"]
        .map((id) => `<li id="${id}"><span n-on-pointerdown="koya.grabOrTouch($refs.list, $el, e)">${id}</span></li>`)
        .join("")}</ul>`);
      changes = 0;
      $("#list").addEventListener("change", () => changes++);
      $("#list").scrollIntoView();
    };

    const within = (el, part) => {
      const { left, top, height } = el.getBoundingClientRect();
      return { clientX: left + 5, clientY: top + height * part };
    };

    it("carries a row under the finger until it is lifted, and then says the list changed", () => {
      drawTouchable();
      pointer("pointerdown", $("#a span"));
      expect($("#a").draggable).to.equal(false);
      pointer("pointermove", document, within($("#c"), 0.25));
      expect(order()).to.equal("bac");
      pointer("pointermove", document, { ...within($("#c"), 0.75), pointerId: 8 });
      expect(order()).to.equal("bac", "another finger moves nothing");
      pointer("pointermove", document, within($("#c"), 0.75));
      expect(order()).to.equal("bca");
      expect(changes).to.equal(0);
      pointer("pointerup", document);
      expect(changes).to.equal(1);
      expect($("#a").className).to.equal("");
      pointer("pointermove", document, within($("#b"), 0.25));
      expect(order()).to.equal("bca");
    });

    it("leaves a mouse to drag the row as koya.grab does", () => {
      drawTouchable();
      pointer("pointerdown", $("#a span"), { pointerType: "mouse" });
      expect($("#a").draggable).to.equal(true);
    });
  });

  describe("koya.sortable", () => {
    const press = (selector) => $(selector).dispatchEvent(new PointerEvent("pointerdown", { bubbles: true }));

    const release = () => document.dispatchEvent(new PointerEvent("pointerup"));

    const drag = (type, el, at = {}) => {
      const event = new DragEvent(type, { bubbles: true, cancelable: true, dataTransfer: new DataTransfer(), ...at });
      el.dispatchEvent(event);
      return event;
    };

    const near = (el, side) => {
      const { left, top, width, height } = el.getBoundingClientRect();
      const part = side === "start" ? 0.25 : 0.75;
      return { clientX: left + width * part, clientY: top + height * part };
    };

    const over = (el, side) => drag("dragover", el, near(el, side));

    it("lets a row be dragged only by its grip, and only while it is held", () => {
      draw();
      expect($("#a").draggable).to.equal(false);
      press("#a .grip");
      expect($("#a").draggable).to.equal(true);
      release();
      expect($("#a").draggable).to.equal(false);
    });

    it("puts the row before or after the one it is over, and says so once it is dropped", () => {
      draw();
      press("#a .grip");
      drag("dragstart", $("#a"));
      expect(over($("#c"), "start").defaultPrevented).to.equal(true, "a drop there is taken");
      expect(order()).to.equal("bac");
      over($("#c"), "end");
      expect(order()).to.equal("bca");
      expect(changes).to.equal(0);
      drag("dragend", $("#a"));
      expect(changes).to.equal(1);
      expect($("#a").draggable).to.equal(false);
      expect($("#a").className).to.equal("");
      press("#b .grip");
      release();
      expect($("#b").draggable).to.equal(false, "and the next row is held by its grip as the first was");
    });

    it("puts the row last when it is over the list below its rows", () => {
      draw({ style: "padding-bottom: 50px" });
      press("#a .grip");
      drag("dragstart", $("#a"));
      const below = drag("dragover", $("#list"), { clientX: 10, clientY: $("#list").getBoundingClientRect().bottom - 5 });
      expect(below.defaultPrevented).to.equal(true);
      expect(order()).to.equal("bca");
      drag("dragend", $("#a"));
    });

    it("goes by the side of the image it is over in a list that runs across", () => {
      draw({ style: "display: flex" });
      press("#c .grip");
      drag("dragstart", $("#c"));
      const { left, top, width, height } = $("#a").getBoundingClientRect();
      drag("dragover", $("#a"), { clientX: left + width * 0.25, clientY: top + height * 0.75 });
      expect(order()).to.equal("cab");
      drag("dragend", $("#c"));
    });

    it("puts the image last when it is past the last one of a list that runs across, and not when it is above", () => {
      draw({ style: "display: flex; padding: 50px" });
      press("#a .grip");
      drag("dragstart", $("#a"));
      const { right, top, height } = $("#c").getBoundingClientRect();
      drag("dragover", $("#list"), { clientX: right + 5, clientY: top - 10 });
      expect(order()).to.equal("abc");
      drag("dragover", $("#list"), { clientX: right + 5, clientY: top + height / 2 });
      expect(order()).to.equal("bca");
      drag("dragend", $("#a"));
    });

    it("takes nothing that is not one of its rows being dragged", () => {
      draw();
      drag("dragstart", $("#a"));
      expect(over($("#c"), "end").defaultPrevented).to.equal(false);
      expect(order()).to.equal("abc");
    });

    it("leaves the outer rows where they are while a row inside one is dragged", () => {
      draw({
        inside: `<div n-scope><ul id="inner" n-ref="list" n-on-init="koya.sortable($el)">${row("x")}${row("y")}</ul></div>`,
      });
      press("#x .grip");
      drag("dragstart", $("#x"));
      over($("#y"), "end");
      expect(order("#inner")).to.equal("yx");
      over($("#c"), "end");
      expect(order()).to.equal("abc");
      drag("dragend", $("#x"));
    });
  });
});
