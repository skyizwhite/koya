import { expect } from "../../bin/chai.js";
import { $, answering, mount, unmount, until } from "./support.js";

describe("koya.picker", () => {
  afterEach(unmount);

  const dialog = (id) => `
    <dialog id="${id}" n-scope="koya.picker($el, { action })" data-action="/${id}" n-on-openpicker="open(e.detail)">
      <div id="${id}-body"></div>
      <div id="${id}-add" hidden n-bind-hidden="!many"><button n-on-click="done()" n-bind-disabled="!chosen.length">Add</button></div>
    </dialog>`;

  const body = (id, item) => ({
    html: `<div id="${id}-body">${["a", "b", "c"]
      .map((key) => `<button data-id="${key}" data-url="/media/${key}.png" data-alt="Alt ${key}" data-name="${key}.png"
                             n-on-click="pick(${item})" n-bind-class.chosen="has(id)" n-bind-disabled="taken(id)"></button>`)
      .join("")}</div>`,
  });

  const open = async (id, item) => {
    const requests = answering(() => body(id, item));
    $(`#${id}-body`).replaceChildren();
    $("#open").click();
    await until(() => $(`#${id} [data-id]`));
    return requests;
  };

  const item = (key) => $(`dialog[open] [data-id=${key}]`);

  const listening = (type) => {
    const heard = [];
    $("#field").addEventListener(type, ({ detail }) => heard.push(detail));
    return heard;
  };

  describe("koya.pickReferences", () => {
    const draw = (many) => {
      mount(`
        <div id="field" n-scope>
          <ul n-ref="list"><li><input type="hidden" value="b"></li></ul>
          <button id="open" data-model="blog" n-on-click="koya.pickReferences($refs.list, $el, { model }, ${many})">Add</button>
        </div>
        ${dialog("reference-picker")}`);
      const picked = [];
      $("#open").addEventListener("picked", ({ detail }) => picked.push(detail));
      return picked;
    };

    it("asks for the contents of the field's model, and takes none it already holds", async () => {
      draw(true);
      const requests = await open("reference-picker", "{ id }");
      expect(requests).to.deep.equal([{ method: "GET", path: "/reference-picker", data: { model: "blog" } }]);
      expect(["a", "b", "c"].map((key) => item(key).disabled)).to.deep.equal([false, true, false]);
    });

    it("gives the many chosen, in the order they were, once they are added", async () => {
      const picked = draw(true);
      await open("reference-picker", "{ id }");
      const add = $("#reference-picker-add button");
      expect(add.disabled).to.equal(true);
      for (const key of ["c", "a"]) item(key).click();
      expect(["a", "c"].map((key) => item(key).className)).to.deep.equal(["chosen", "chosen"]);
      item("c").click();
      expect(item("c").className).to.equal("");
      item("c").click();
      expect(picked).to.deep.equal([]);
      add.click();
      expect(picked).to.deep.equal([["a", "c"]]);
      expect($("dialog").open).to.equal(false);
    });

    it("opens again with nothing chosen", async () => {
      draw(true);
      await open("reference-picker", "{ id }");
      item("a").click();
      $("dialog").close();
      await open("reference-picker", "{ id }");
      expect(item("a").className).to.equal("");
      expect($("#reference-picker-add button").disabled).to.equal(true);
    });

    it("gives the one of a field that takes one as it is picked, the one it holds included", async () => {
      const picked = draw(false);
      await open("reference-picker", "{ id }");
      expect($("#reference-picker-add").hidden).to.equal(true);
      item("b").click();
      expect(picked).to.deep.equal([["b"]]);
      expect($("dialog").open).to.equal(false);
    });
  });

  it("gives the images chosen for a field of many, and takes none it already holds", async () => {
    mount(`
      <div id="field" n-scope>
        <ul n-ref="list"><li><input type="hidden" value="a"></li></ul>
        <button id="open" n-on-click="koya.pickMedia($refs.list, $el)">Add</button>
      </div>
      ${dialog("media-picker")}`);
    const picked = [];
    $("#open").addEventListener("picked", ({ detail }) => picked.push(detail));
    await open("media-picker", "{ id }");
    expect(item("a").disabled).to.equal(true);
    for (const key of ["b", "c"]) item(key).click();
    $("#media-picker-add button").click();
    expect(picked).to.deep.equal([["b", "c"]]);
  });

  describe("koya.mediaField", () => {
    const draw = () =>
      mount(`
        <div id="field" n-scope="koya.mediaField({ id, url, alt, name, none })" data-id="old" data-url="/media/old.png" data-alt="Old" data-name="old.png" data-none="No image">
          <input type="hidden" n-ref="input" n-bind-value="media.id">
          <img n-bind-src="media.url" n-bind-alt="media.alt">
          <span n-bind-textcontent="media.name"></span>
          <button id="open" n-on-click="choose()">Select</button>
          <button id="clear" n-on-click="clear()">Clear</button>
        </div>
        ${dialog("media-picker")}`);

    const shown = () => [$("#field input").value, $("#field img").getAttribute("src"), $("#field img").alt, $("#field span").textContent];

    it("shows the image picked in place of the one it held, and says it changed", async () => {
      draw();
      const heard = listening("change");
      expect(shown()).to.deep.equal(["old", "/media/old.png", "Old", "old.png"]);
      await open("media-picker", "{ id, url, alt, name }");
      item("b").click();
      expect(shown()).to.deep.equal(["b", "/media/b.png", "Alt b", "b.png"]);
      expect(heard).to.have.length(1);
      expect($("dialog").open).to.equal(false);
    });

    it("picks the one image from the dialog a field of many used before it", async () => {
      draw();
      const many = { many: true, held: ["b"], onpick: () => {} };
      $("dialog").dispatchEvent(new CustomEvent("openpicker", { detail: many }));
      $("dialog").close();
      await open("media-picker", "{ id, url, alt, name }");
      item("b").click();
      expect($("#field input").value).to.equal("b");
      expect($("dialog").open).to.equal(false);
    });

    it("holds nothing once it is cleared, and says it changed", () => {
      draw();
      const heard = listening("change");
      $("#clear").click();
      expect(shown()).to.deep.equal(["", "", "", "No image"]);
      expect(heard).to.have.length(1);
    });
  });
});
