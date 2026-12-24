import { expect } from "../../bin/chai.js";
import { $, answering, mount, unmount, until } from "./support.js";

describe("koya.quill", () => {
  let base;

  beforeEach(() => {
    base = document.createElement("base");
    base.href = "https://koya.test/";
    document.head.append(base);
  });

  afterEach(() => {
    unmount();
    base.remove();
  });

  const draw = (html) => {
    mount(`
      <div id="label">body</div>
      <input type="hidden" id="body">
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

  it("leaves a content it only opened as it was stored", () => {
    const stored = "<h2>Title</h2><p>one &amp; two</p>\n\n<p></p><blockquote>q</blockquote>";
    draw(stored);
    expect(saved()).to.equal(stored);
  });

  it("saves what is typed, and says it changed", () => {
    const quill = draw("<p>One</p><p>Two</p>");
    let heard = 0;
    $("#body").addEventListener("input", () => heard++);
    quill.insertText(7, "!", "user");
    expect(saved()).to.equal("<p>One</p>\n<p>Two!</p>");
    expect(heard).to.equal(1);
  });

  it("goes back to what was stored once what was typed is taken back", () => {
    const stored = "<p>One</p><p>Two</p>";
    const quill = draw(stored);
    quill.insertText(3, "!", "user");
    quill.deleteText(3, 1, "user");
    expect(saved()).to.equal(stored);
  });

  it("saves nothing once it is emptied", () => {
    const quill = draw("<p>One</p>");
    quill.setText("", "user");
    expect(saved()).to.equal("");
  });

  it("keeps an ideographic space that is stored, and its format", () => {
    const quill = draw("<p>　一　<strong>二　</strong></p>");
    quill.insertText(quill.getLength() - 1, "。", "user");
    expect(saved()).to.equal("<p>　一　<strong>二　。</strong></p>");
  });

  it("keeps an ideographic space that is pasted", () => {
    const quill = draw("");
    paste(quill, "<p>　一　二</p>");
    expect(saved()).to.contain("　一　二");
  });

  it("saves plain spaces between words, not non-breaking ones", () => {
    const quill = draw("<p>one</p>");
    quill.insertText(3, " two three", "user");
    expect(saved()).to.equal("<p>one two three</p>");
  });

  it("keeps an empty line", () => {
    const quill = draw("<p>one</p>");
    quill.insertText(3, "\n\ntwo", "user");
    expect(saved()).to.equal("<p>one</p>\n<p><br></p>\n<p>two</p>");
  });

  it("keeps a blank line a code block starts with", () => {
    const quill = draw("<pre>\n\none</pre>");
    expect(quill.getText()).to.equal("\none\n");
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
