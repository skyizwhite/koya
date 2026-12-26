import { expect } from "../../bin/chai.js";
import { $, answering, mount, unmount, until } from "./support.js";

describe("koya.keepScroll", () => {
  afterEach(unmount);

  const box = (id, width = 1000) =>
    `<div id="${id}" style="width: 200px; overflow-x: auto" n-on-init="koya.keepScroll($el)">
       <div style="width: ${width}px; height: 10px"></div>
     </div>`;

  const list = (inside) => `<div id="list">${inside}</div>`;

  const draw = (inside) => mount(`<button type="button" n-scope n-on-click="$get('/list')">Sort</button>${list(inside)}`);

  const swap = async () => {
    const before = $("#list");
    $("button").click();
    await until(() => $("#list") !== before);
  };

  it("leaves a box scrolled where it was when an answer draws it again", async () => {
    answering(() => ({ html: list(box("one") + box("two")) }));
    draw(box("one") + box("two"));
    $("#one").scrollLeft = 150;
    await swap();
    expect($("#one").scrollLeft).to.equal(150);
    expect($("#two").scrollLeft).to.equal(0);
    $("#one").scrollLeft = 0;
    await swap();
    expect($("#one").scrollLeft).to.equal(0);
  });

  it("does so after an answer that had no box, as a search with no match", async () => {
    const answers = ["", box("kept")];
    answering(() => ({ html: list(answers.shift()) }));
    draw(box("kept"));
    $("#kept").scrollLeft = 150;
    await swap();
    await swap();
    expect($("#kept").scrollLeft).to.equal(150);
  });
});
