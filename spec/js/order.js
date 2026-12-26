import { expect } from "../../bin/chai.js";
import { $, answering, mount, refusal, toast, unmount, unreachable, until } from "./support.js";

describe("koya.savedOrder", () => {
  afterEach(unmount);

  const draw = () =>
    mount(`<form method="post" action="/order" n-scope="koya.savedOrder()" n-on-change="save($el)">
             <ul id="list" n-ref="list" n-on-init="keep($el)">
               ${["a", "b", "c"]
                 .map(
                   (id) => `<li id="${id}"><input type="hidden" name="model" value="${id}">
                              <button type="button" n-on-click="koya.moveRow($refs.list, $el, 1)">Down</button></li>`,
                 )
                 .join("")}
             </ul>
           </form>`);

  const down = (id) => $(`#${id} button`).click();

  const order = () => Array.from($("#list").children, ({ id }) => id).join("");

  const sent = (requests) => requests.map(({ data }) => data.model.join(""));

  it("sends the names in their new order as a row is moved", async () => {
    const requests = answering(() => ({}));
    draw();
    down("a");
    await until(() => requests.length === 1);
    expect(requests[0]).to.deep.equal({ method: "POST", path: "/order", data: { model: ["b", "a", "c"] } });
  });

  it("sends one order at a time, and then the last one made meanwhile", async () => {
    const answers = [];
    const requests = answering(() => new Promise((resolve) => answers.push(resolve)));
    draw();
    down("a");
    down("a");
    down("b");
    await until(() => answers.length === 1);
    expect(sent(requests)).to.deep.equal(["bac"]);
    answers[0]({});
    await until(() => answers.length === 2);
    expect(sent(requests)).to.deep.equal(["bac", "cba"]);
    answers[1]({});
  });

  it("puts the rows back as they were last saved when an order is not saved, and keeps the focus", async () => {
    let answer = () => ({});
    const requests = answering(() => answer());
    draw();
    down("a");
    await until(() => requests.length === 1);
    await new Promise((resolve) => setTimeout(resolve, 5));
    answer = () => refusal(404, "Space not found.");
    down("a");
    await until(() => order() === "bac");
    expect(toast()).to.equal("Space not found.");
    expect(document.activeElement).to.equal($("#a button"));
    answer = unreachable;
    down("b");
    await until(() => toast() === "The server could not be reached.");
    await until(() => order() === "bac");
  });
});
