import { expect } from "../../bin/chai.js";
import { $, mount, unmount } from "./support.js";

describe("koya.editor", () => {
  const realConfirm = window.confirm;
  let asked;
  let agrees;

  beforeEach(() => {
    asked = 0;
    agrees = false;
    window.confirm = (question) => {
      if (question === "Leave?") asked++;
      return agrees;
    };
  });

  afterEach(() => {
    unmount();
    window.confirm = realConfirm;
    window.dispatchEvent(new PageTransitionEvent("pageshow", { persisted: true }));
  });

  const draw = (unsaved = false) =>
    mount(`
      <div id="editor" n-scope="koya.editor($el, ${unsaved})">
        <form id="editor-form" method="post" n-on-input="track()">
          <input name="f-title" value="Drawn">
        </form>
        <button n-bind-disabled="unchanged()">Save</button>
      </div>`);

  const type = (value) => {
    $("input").value = value;
    $("input").dispatchEvent(new Event("input", { bubbles: true }));
  };

  const browserAsks = () => !window.dispatchEvent(new Event("beforeunload", { cancelable: true }));

  it("lets a page left as it was drawn go without asking", () => {
    draw();
    expect($("button").disabled).to.equal(true);
    expect(koya.mayLeave({ question: "Leave?" })).to.equal(true);
    expect(asked).to.equal(0);
    expect(browserAsks()).to.equal(false);
  });

  it("asks before leaving what was typed, and stays when told to", () => {
    draw();
    type("Typed");
    expect($("button").disabled).to.equal(false);
    expect(koya.mayLeave({ question: "Leave?" })).to.equal(false);
    expect(asked).to.equal(1);
    expect(browserAsks()).to.equal(true);
    agrees = true;
    expect(koya.mayLeave({ question: "Leave?" })).to.equal(true, "and goes when told to");
  });

  it("has nothing to save once what was typed is taken back", () => {
    draw();
    type("Typed");
    type("Drawn");
    expect($("button").disabled).to.equal(true);
    expect(koya.mayLeave({ question: "Leave?" })).to.equal(true);
    expect(browserAsks()).to.equal(false);
  });

  it("takes a restored or duplicated content as unsaved before anything is typed", () => {
    draw(true);
    expect($("button").disabled).to.equal(false);
    expect(browserAsks()).to.equal(true);
  });

  it("forgets an editor that is gone from the page", () => {
    draw();
    type("Typed");
    unmount();
    expect(koya.mayLeave({ question: "Leave?" })).to.equal(true);
    expect(browserAsks()).to.equal(false);
  });

  it("does not ask on a move the server makes, and asks again on a page come back to", () => {
    draw();
    type("Typed");
    koya.leave();
    expect(browserAsks()).to.equal(false);
    window.dispatchEvent(new PageTransitionEvent("pageshow", { persisted: true }));
    expect(browserAsks()).to.equal(true);
  });
});
