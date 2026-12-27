import { expect } from "../../bin/chai.js";
import { $, answering, changed, fill, mount, refusal, toast, unmount, unreachable, until } from "./support.js";

describe("koya.uploader", () => {
  afterEach(unmount);

  beforeEach(() =>
    mount(`
      <form id="search"><input name="q" value="cat"></form>
      <form method="post" n-scope="koya.uploader({ action, limit, limitMessage, redraw, search, uploading, doneOne, doneMany, doneOfOne, doneOfMany, stopped, refusal })"
            n-on-change="upload(e.target)"
            data-action="/upload" data-limit="4" data-limit-message="Too large." data-redraw="/media" data-search="search"
            data-uploading="Uploading {name} ({at} of {total})" data-done-one="Uploaded {done} file." data-done-many="Uploaded {done} files."
            data-done-of-one="Uploaded {done} of {total} file." data-done-of-many="Uploaded {done} of {total} files."
            data-stopped="The rest were not sent: {reason}" data-refusal="the upload was refused ({status})">
        <input type="file" multiple n-bind-disabled="busy">
        <dialog n-ref="dialog"><progress n-bind-max="total || 1" n-bind-value="sent"></progress><p id="status" n-bind-textcontent="status"></p><p id="error" n-bind-textcontent="error"></p></dialog>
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

  it("shows how far it is, and takes no other files until it is done", async () => {
    const shown = [];
    await upload(() => {
      const { disabled, value } = $("input[type=file]");
      shown.push([$("#status").textContent, $("progress").position, disabled, value]);
    }, image("a.png"), image("b.png"));
    expect(shown).to.deep.equal([
      ["Uploading a.png (1 of 2)", 0, true, ""],
      ["Uploading b.png (2 of 2)", 0.5, true, ""],
    ]);
  });

  it("shows a file name as it is, whatever is written in it", async () => {
    await upload((name) => refusal(422, `${name} is not an image.`), image("{done} $& {total}.png"));
    expect($("#error").textContent).to.equal("{done} $& {total}.png: {done} $& {total}.png is not an image.");
    const shown = [];
    await upload(() => void shown.push($("#status").textContent), image("{at} $&.png"));
    expect(shown).to.deep.equal(["Uploading {at} $&.png (1 of 1)"]);
  });

  it("goes on past an image that is too large or refused, and says why of each", async () => {
    const requests = await upload(
      (name) => ({ "b.png": refusal(422, "Not an image."), "c.png": refusal(413, "Too long.") })[name],
      image("a.png", "large"), image("b.png", "full"), image("c.png"), image("d.png"),
    );
    expect(sent(requests)).to.deep.equal(["b.png", "c.png", "d.png"]);
    expect($("dialog").open).to.equal(true);
    expect($("#status").textContent).to.equal("Uploaded 1 of 4 files.");
    expect($("#error").textContent).to.equal("a.png: Too large.\nb.png: Not an image.\nc.png: Too long.");
    expect(toast()).to.equal("Too long.", "with no toast of its own over the open dialog");
  });

  it("says how many went well, one file or several", async () => {
    await upload(() => {}, image("a.png"));
    expect(toast()).to.equal("Uploaded 1 file.");
  });

  it("says nothing of an earlier refusal once an upload goes well", async () => {
    await upload(() => refusal(422, "Not an image."), image("a.png"));
    await upload(() => {}, image("b.png"));
    expect($("#error").textContent).to.equal("");
  });

  it("stops when the server cannot be reached, and says the rest were not sent", async () => {
    const requests = await upload((name) => name === "b.png" && unreachable(), image("a.png"), image("b.png"), image("c.png"));
    expect(sent(requests)).to.deep.equal(["a.png", "b.png"]);
    expect($("#status").textContent).to.equal("Uploaded 1 of 3 files.");
    expect($("#error").textContent).to.equal("The rest were not sent: The server could not be reached.");
    expect($("input[type=file]").disabled).to.equal(false);
  });

  it("says the status of a refusal that gives no reason", async () => {
    await upload(() => ({ status: 502 }), image("a.png"));
    expect($("#error").textContent).to.equal("The rest were not sent: the upload was refused (502)");
  });

  describe("when its dialog was closed meanwhile", () => {
    const closedMeanwhile = (answer) =>
      upload(() => {
        $("dialog").close();
        return answer();
      }, image("a.png"));

    it("says in a toast what was refused", async () => {
      await closedMeanwhile(() => refusal(422, "Not an image."));
      expect(toast()).to.equal("Uploaded 0 of 1 file. a.png: Not an image.");
    });

    it("says in a toast that the server could not be reached", async () => {
      await closedMeanwhile(unreachable);
      expect(toast()).to.equal("Uploaded 0 of 1 file. The rest were not sent: The server could not be reached.");
    });

    it("leaves the toast the server drew when it stops", async () => {
      await closedMeanwhile(() => refusal(404, "Space not found."));
      expect(toast()).to.equal("Space not found.");
    });
  });
});
