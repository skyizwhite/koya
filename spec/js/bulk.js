import { expect } from "../../bin/chai.js";
import { $, answering, mount, unmount } from "./support.js";

describe("koya.bulk", () => {
  afterEach(unmount);

  beforeEach(() =>
    mount(`
      <form method="post" n-scope="koya.bulk({ ids })" data-ids='["a","b","c"]'>
        <input id="all" type="checkbox" n-bind-checked="all()" n-bind-indeterminate="partly()" n-on-change="pickAll($el.checked)">
        ${["a", "b", "c"]
          .map((id) => `<input id="${id}" type="checkbox" value="${id}" n-bind-checked="picked($el.value)" n-on-change="pick($el.value, $el.checked)">`)
          .join("")}
        <div id="bar" hidden n-bind-hidden="!count()"><span n-bind-textcontent="count()"></span></div>
        <button type="button" n-on-click="$post('/bulk', { id: chosen })">Delete</button>
      </form>`),
  );

  const shown = () => ({
    all: $("#all").indeterminate ? "partly" : $("#all").checked,
    picked: ["a", "b", "c"].filter((id) => $(`#${id}`).checked),
    bar: $("#bar").hidden ? null : $("#bar").textContent,
  });

  it("starts with nothing chosen and no bar", () => {
    expect(shown()).to.deep.equal({ all: false, picked: [], bar: null });
  });

  it("follows each row chosen and let go", () => {
    $("#a").click();
    $("#c").click();
    expect(shown()).to.deep.equal({ all: "partly", picked: ["a", "c"], bar: "2" });
    $("#a").click();
    expect(shown()).to.deep.equal({ all: "partly", picked: ["c"], bar: "1" });
    $("#c").click();
    expect(shown()).to.deep.equal({ all: false, picked: [], bar: null });
  });

  it("is all chosen once every row is", () => {
    for (const id of ["a", "b", "c"]) $(`#${id}`).click();
    expect(shown()).to.deep.equal({ all: true, picked: ["a", "b", "c"], bar: "3" });
  });

  it("chooses every row at once, and lets every one go", () => {
    $("#b").click();
    $("#all").click();
    expect(shown()).to.deep.equal({ all: true, picked: ["a", "b", "c"], bar: "3" });
    $("#all").click();
    expect(shown()).to.deep.equal({ all: false, picked: [], bar: null });
  });

  it("sends only the rows still chosen", () => {
    const requests = answering(() => {});
    $("#all").click();
    $("#b").click();
    $("button").click();
    expect(requests).to.deep.equal([{ method: "POST", path: "/bulk", data: { id: ["a", "c"] } }]);
  });
});
