import { expect } from "../../bin/chai.js";
import { $, answering, changed, mount, refusal, toast, unmount, unreachable, until } from "./support.js";

describe("koya.settling", () => {
  afterEach(unmount);

  const draw = () =>
    mount(`
      <div n-scope>
        <select data-action="/status" n-bind-disabled="$fetching"
                n-on-change="$post(action, { to: $el.value }).then(koya.settling($el))">
          <option>New</option><option selected>Done</option><option>Closed</option>
        </select>
      </div>`);

  const choose = async (value) => {
    const select = $("select");
    select.value = value;
    changed(select);
    await until(() => !select.disabled);
    await new Promise((resolve) => setTimeout(resolve));
  };

  it("keeps a choice that was saved", async () => {
    draw();
    const requests = answering(() => {});
    await choose("Closed");
    expect(requests).to.deep.equal([{ method: "POST", path: "/status", data: { to: "Closed" } }]);
    expect($("select").value).to.equal("Closed");
  });

  it("goes back to the choice the page was drawn with when one is refused", async () => {
    draw();
    answering(() => refusal(409, "Changed elsewhere."));
    await choose("Closed");
    expect($("select").value).to.equal("Done");
    expect(toast()).to.equal("Changed elsewhere.");
  });

  it("goes back to the last choice saved when the server cannot be reached", async () => {
    draw();
    answering(() => {});
    await choose("Closed");
    answering(unreachable);
    await choose("New");
    expect($("select").value).to.equal("Closed");
    expect(toast()).to.equal("The server could not be reached.");
  });
});
