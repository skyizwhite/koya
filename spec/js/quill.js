import { expect } from "../../bin/chai.js";
import { $, answering, mount, unmount, until } from "./support.js";

describe("koya.quill", () => {
  const realConfirm = window.confirm;
  let base;

  beforeEach(() => {
    base = document.createElement("base");
    base.href = "https://koya.test/";
    document.head.append(base);
  });

  afterEach(() => {
    unmount();
    base.remove();
    window.confirm = realConfirm;
  });

  const draw = (html) => {
    mount(`
      <div id="label">body</div>
      <form><input type="hidden" id="body"></form>
      <div id="holder" n-scope data-input="body" data-label="label"></div>
      <dialog id="media-picker" n-scope="koya.picker($el, { action })" data-action="/media-picker" n-on-openpicker="open(e.detail)">
        <div id="media-picker-body"></div>
      </dialog>`);
    $("#body").value = html;
    koya.quill($("#holder"), { input: "body", label: "label" });
    return Quill.find($("#holder"));
  };

  const saved = () => $("#body").value;

  const paste = (quill, html) => {
    quill.setSelection(0);
    const clipboardData = new DataTransfer();
    clipboardData.setData("text/html", html);
    quill.root.dispatchEvent(new ClipboardEvent("paste", { clipboardData, bubbles: true, cancelable: true }));
  };

  it("saves what is typed, and says so to the form", () => {
    const quill = draw("<p>One</p><p>Two</p>");
    let heard = 0;
    $("form").addEventListener("input", () => heard++);
    quill.insertText(7, "!", "user");
    expect(saved()).to.equal("<p>One</p>\n<p>Two!</p>");
    expect(heard).to.equal(1);
  });

  it("is no unsaved change until it is edited, nor once the edit is undone", async () => {
    window.confirm = () => false;
    const stored = "<h2>　Title</h2><p>one &amp;&nbsp; two　</p>\n\n<p></p><pre>\n\n　code</pre>";
    mount(`
      <div id="editor" n-scope="koya.editor($el, false)">
        <form id="editor-form" n-on-input="track()" n-on-change="track()">
          <input type="hidden" id="body" name="body">
          <div id="holder" data-input="body" data-label="label" n-on-init="koya.quill($el, { input, label })"></div>
        </form>
        <button id="save" n-bind-disabled="unchanged()">Save</button>
      </div>`, () => ($("#body").value = stored));
    const quill = Quill.find($("#holder"));
    const settled = async () => {
      await new Promise((resolve) => setTimeout(resolve, 20));
      return [$("#save").disabled, koya.mayLeave(), saved() === stored];
    };
    quill.focus();
    quill.setSelection(2, 3, "user");
    quill.blur();
    quill.history.undo();
    expect(await settled()).to.deep.equal([true, true, true]);
    quill.insertText(3, "!", "user");
    expect($("#save").disabled).to.equal(false);
    quill.history.undo();
    expect(await settled()).to.deep.equal([true, true, true]);
    paste(quill, "<p>　pasted</p>");
    expect($("#save").disabled).to.equal(false);
    quill.history.undo();
    expect(await settled()).to.deep.equal([true, true, true]);
  });

  it("goes back to what was stored once what was typed is taken back", () => {
    const stored = "<p>One</p><p>Two</p>";
    const quill = draw(stored);
    quill.insertText(3, "!", "user");
    quill.deleteText(3, 1, "user");
    expect(saved()).to.equal(stored);
  });

  it("saves nothing once it is emptied, but not while it holds an image", () => {
    const quill = draw('<p>One<img src="/media/a.png"></p>');
    quill.deleteText(0, 3, "user");
    expect(saved()).to.equal('<p><img src="/media/a.png"></p>');
    quill.setText("", "user");
    expect(saved()).to.equal("");
  });

  it("keeps an ideographic space that is stored, and its format, after an image too", () => {
    const quill = draw('<p>　一　<img src="/media/a.png">　<strong>二　</strong></p>');
    quill.insertText(quill.getLength() - 1, "。", "user");
    expect(saved()).to.equal('<p>　一　<img src="/media/a.png">　<strong>二　。</strong></p>');
  });

  it("closes up the other spaces around an ideographic space as it does elsewhere", () => {
    const quill = draw("<p> 　one  　 <b>two　</b>\n　&nbsp; three 　 </p>");
    expect(quill.getText()).to.equal("　one 　 two　 　  three 　\n");
  });

  it("keeps the line that ends with an ideographic space or holds one before a block", () => {
    const quill = draw("<ul><li>　one<ul><li>two</li></ul></li><li>three　 <ul><li>four</li></ul></li></ul>");
    expect(quill.getText()).to.equal("　one\ntwo\nthree　\nfour\n");
  });

  it("keeps ideographic spaces with no other text, as a line or beside a format", () => {
    const lines = draw("<ul><li>　<ul><li>one</li></ul></li></ul>");
    expect(lines.getText()).to.equal("　\none\n");
    unmount();
    const beside = draw("<p>　 <b>one</b> 　</p>");
    expect(beside.getText()).to.equal("　 one 　\n");
  });

  it("keeps an ideographic space that is pasted", () => {
    const quill = draw("");
    paste(quill, "<p>　一　二</p>");
    expect(saved()).to.contain("　一　二");
  });

  it("saves plain spaces between words, and a non-breaking one only where two would close up", () => {
    const quill = draw("<p>one</p>");
    quill.insertText(3, " two & three  four", "user");
    expect(saved()).to.equal("<p>one two &amp; three&nbsp; four</p>");
  });

  it("keeps an empty line", () => {
    const quill = draw("<p>one</p>");
    quill.insertText(3, "\n\ntwo", "user");
    expect(saved()).to.equal("<p>one</p>\n<p><br></p>\n<p>two</p>");
  });

  it("leaves the spaces and lines of a code block as they are", () => {
    const quill = draw("<pre>　one\n　　two  three</pre>");
    expect(quill.getText()).to.equal("　one\n　　two  three\n");
  });

  it("puts the image picked where the cursor was", async () => {
    const quill = draw("<p>onetwo</p>");
    answering(() => ({
      html: `<div id="media-picker-body"><button data-url="/media/website/a.png" n-on-click="pick({ id: 'a', url })"></button></div>`,
    }));
    quill.setSelection(3);
    document.querySelector(".ql-toolbar .ql-image").click();
    await until(() => $("#media-picker-body button"));
    $("#media-picker-body button").click();
    expect(saved()).to.equal('<p>one<img src="/media/website/a.png">two</p>');
    expect(quill.getSelection().index).to.equal(4);
  });

  it("is a text box named by its field", () => {
    const { root } = draw("");
    expect(["role", "aria-multiline", "aria-labelledby"].map((name) => root.getAttribute(name))).to.deep.equal(["textbox", "true", "label"]);
  });
});
