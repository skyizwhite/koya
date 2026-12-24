import { expect } from "../../bin/chai.js";
import { $, answering, changed, fill, mount, refusal, toast, unmount, unreachable, until } from "./support.js";

describe("koya.uploader", () => {
  afterEach(unmount);

  beforeEach(() =>
    mount(`
      <form id="search"><input name="q" value="cat"></form>
      <form method="post" n-scope="koya.uploader({ action, limit, limitMessage, redraw, search })" n-on-change="upload(e.target)"
            data-action="/upload" data-limit="4" data-limit-message="Too large." data-redraw="/media" data-search="search">
        <input type="file" multiple n-bind-disabled="busy">
        <dialog n-ref="dialog"><p id="status" n-bind-textcontent="status"></p><p id="error" n-bind-textcontent="error"></p></dialog>
      </form>`),
  );

  const image = (name, content = "x") => new File([content], name);

  const upload = async (answer, ...files) => {
    const requests = answering(({ path, data }) => (path === "/upload" ? answer(data.file.name) : undefined));
    fill($("input[type=file]"), ...files);
    changed($("input[type=file]"));
    await until(() => requests.some(({ path }) => path === "/media"));
    return requests;
  };

  const sent = (requests) => requests.filter(({ path }) => path === "/upload").map(({ data }) => data.file.name);

  it("sends each image on its own, then draws the list again as it was searched", async () => {
    const requests = await upload(() => {}, image("a.png"), image("b.png"));
    expect(sent(requests)).to.deep.equal(["a.png", "b.png"]);
    expect(requests.at(-1)).to.deep.equal({ method: "GET", path: "/media", data: { q: "cat" } });
    expect($("dialog").open).to.equal(false);
    expect(toast()).to.equal("Uploaded 2 files.");
  });

  it("goes on past an image that is too large or refused, and says why of each", async () => {
    const requests = await upload(
      (name) => (name === "b.png" ? refusal(422, "Not an image.") : undefined),
      image("a.png", "large"), image("b.png"), image("c.png"),
    );
    expect(sent(requests)).to.deep.equal(["b.png", "c.png"]);
    expect($("dialog").open).to.equal(true);
    expect($("#status").textContent).to.equal("Uploaded 1 of 3 files.");
    expect($("#error").textContent).to.equal("a.png: Too large.\nb.png: Not an image.");
  });

  it("stops when the server cannot be reached, and says the rest were not sent", async () => {
    const requests = await upload((name) => name === "b.png" && unreachable(), image("a.png"), image("b.png"), image("c.png"));
    expect(sent(requests)).to.deep.equal(["a.png", "b.png"]);
    expect($("#status").textContent).to.equal("Uploaded 1 of 3 files.");
    expect($("#error").textContent).to.equal("The rest were not sent: The server could not be reached.");
    expect($("input[type=file]").disabled).to.equal(false);
  });

  it("says what was refused in a toast when its dialog was closed meanwhile", async () => {
    await upload(() => {
      $("dialog").close();
      return { status: 422, html: "Not an image." };
    }, image("a.png"));
    expect(toast()).to.equal("Uploaded 0 of 1 file. a.png: Not an image.");
  });
});
