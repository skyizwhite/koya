import { expect } from "../../bin/chai.js";
import { $, answering, mount, refusal, toast, unmount, unreachable, until } from "./support.js";

describe("koya.savedOrder", () => {
  afterEach(unmount);

  const draw = () =>
    mount(`<form method="post" action="/order" n-scope="koya.savedOrder()" n-on-change="save($el)"
                 n-on-pageshow.window="e.persisted && catchUp()">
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

  describe("on a page gone back to", () => {
    const comeBack = () => window.dispatchEvent(new PageTransitionEvent("pageshow", { persisted: true }));

    const pageListing = (...names) => ({
      html: `<ul id="list">${names.map((name) => `<li><input type="hidden" name="model" value="${name}"></li>`).join("")}</ul>`,
    });

    it("takes the order the server has by now, and sends the next one from there", async () => {
      const requests = answering(({ method }) => (method === "GET" ? pageListing("c", "gone", "a") : {}));
      draw();
      comeBack();
      await until(() => order() === "cab");
      expect(requests).to.have.length(1);
      expect(requests[0].path).to.equal(window.location.pathname);
      down("c");
      await until(() => requests.length === 2);
      expect(requests[1].data.model.join("")).to.equal("acb");
    });

    it("leaves the rows when a move was made before the answer", async () => {
      let answer;
      const requests = answering(({ method }) => (method === "GET" ? new Promise((resolve) => (answer = resolve)) : {}));
      draw();
      comeBack();
      await until(() => answer);
      down("a");
      await until(() => requests.length === 2);
      answer(pageListing("c", "b", "a"));
      await new Promise((resolve) => setTimeout(resolve, 5));
      expect(order()).to.equal("bac");
    });

    it("leaves the rows when the server cannot be reached", async () => {
      const requests = answering(unreachable);
      draw();
      comeBack();
      await until(() => requests.length === 1);
      await new Promise((resolve) => setTimeout(resolve, 5));
      expect(order()).to.equal("abc");
    });
  });
});
