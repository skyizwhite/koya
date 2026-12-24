import { expect } from "../../bin/chai.js";
import { $, answering, fill, mount, refusal, unmount, unreachable, until } from "./support.js";

describe("koya.importer", () => {
  afterEach(unmount);

  beforeEach(() =>
    mount(`
      <form method="post" n-scope="koya.importer({ begin, next, finish, pieceBytes })" n-on-submit.prevent="start()"
            data-begin="/begin" data-next="/next" data-finish="/finish" data-piece-bytes="4">
        <input type="hidden" id="import-id" n-ref="id" value="">
        <input type="file" n-ref="file">
        <progress n-ref="bar" n-bind-max="total || 1" n-bind-value="sent"></progress>
        <p id="status" n-bind-textcontent="status"></p>
        <p id="error" n-bind-textcontent="error"></p>
        <button n-bind-disabled="busy">Import</button>
      </form>`),
  );

  const begun = { html: '<input type="hidden" id="import-id" n-ref="id" value="i1">' };

  const start = async (answers) => {
    const requests = answering(({ path }) => (answers[path] ? answers[path]() : undefined));
    fill($("input[type=file]"), new File(["0123456789"], "space.zip"));
    $("button").click();
    await until(() => !$("button").disabled);
    return Promise.all(
      requests.map(async ({ path, data: { piece, ...data } }) => [path, piece ? { ...data, piece: await piece.text() } : data]),
    );
  };

  it("sends the archive in pieces, in order, under the id it was given, then finishes", async () => {
    const requests = await start({ "/begin": () => begun, "/finish": () => refusal(409, "The space exists.") });
    expect(requests).to.deep.equal([
      ["/begin", {}],
      ["/next", { id: "i1", offset: "0", piece: "0123" }],
      ["/next", { id: "i1", offset: "4", piece: "4567" }],
      ["/next", { id: "i1", offset: "8", piece: "89" }],
      ["/finish", { id: "i1" }],
    ]);
    expect($("#error").textContent).to.equal("The space exists.");
  });

  it("shows how much is sent, then waits with no measure while the space is made", async () => {
    const shown = [];
    const show = () => shown.push([$("progress").position, $("#status").textContent]);
    await start({
      "/begin": () => begun,
      "/next": () => show(),
      "/finish": () => {
        show();
        return refusal(409, "The space exists.");
      },
    });
    expect(shown).to.deep.equal([
      [0, "Uploading 0.0 MB of 0.0 MB"],
      [0.4, "Uploading 0.0 MB of 0.0 MB"],
      [0.8, "Uploading 0.0 MB of 0.0 MB"],
      [-1, "Making the space. The server answers nothing else until it is done."],
    ]);
  });

  it("stops at a piece that is refused, and says why", async () => {
    let pieces = 0;
    const requests = await start({ "/begin": () => begun, "/next": () => (++pieces === 2 ? refusal(400, "Out of order.") : undefined) });
    expect(requests.map(([path]) => path)).to.deep.equal(["/begin", "/next", "/next"]);
    expect($("#error").textContent).to.equal("Out of order.");
    expect($("progress").value).to.equal(4);
  });

  it("sends no piece when it cannot begin", async () => {
    const requests = await start({ "/begin": unreachable });
    expect(requests.map(([path]) => path)).to.deep.equal(["/begin"]);
    expect($("#error").textContent).to.equal("The server could not be reached.");
  });

  it("says the status of a refusal that gives no reason", async () => {
    await start({ "/begin": () => ({ status: 502 }) });
    expect($("#error").textContent).to.equal("The import was refused (502).");
  });
});
