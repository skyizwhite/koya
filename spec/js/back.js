import { expect } from "../../bin/chai.js";
import { $, mount, unmount } from "./support.js";

describe("koya.back", () => {
  const arriveFrom = (referrer) => {
    Object.defineProperty(document, "referrer", { configurable: true, value: referrer });
    unmount();
    mount(`<a href="/" title="Back to spaces" data-previous="Back"
              n-on-init="koya.back($el, '/settings', '/login', { previous })"><svg></svg><span>Back to spaces</span></a>`);
    return $("a").getAttribute("href");
  };

  const page = (path) => location.origin + path;

  beforeEach(() => sessionStorage.clear());

  afterEach(() => {
    unmount();
    sessionStorage.clear();
    delete document.referrer;
  });

  it("leads to the page this one was opened from, as it was searched", () => {
    expect(arriveFrom(page("/s/website/m/blog?q=a&page=2"))).to.equal("/s/website/m/blog?q=a&page=2");
  });

  it("says so of any page, the one that lists the spaces included", () => {
    expect(arriveFrom(page("/"))).to.equal("/");
    expect($("a").textContent).to.equal("Back");
    expect($("a").title).to.equal("Back");
  });

  it("still does after going between the pages it is on", () => {
    arriveFrom(page("/s/website/media"));
    expect(arriveFrom(page("/settings"))).to.equal("/s/website/media");
    expect(arriveFrom(page("/settings/security"))).to.equal("/s/website/media");
  });

  it("leads to the last page they were opened from", () => {
    arriveFrom(page("/s/website/media"));
    expect(arriveFrom(page("/s/settings/keys"))).to.equal("/s/settings/keys");
  });

  it("is left as it was drawn when there is no such page, whatever an earlier visit was opened from", () => {
    for (const referrer of ["", page("/login?next=%2Fsettings"), "https://elsewhere.test/s/website"]) {
      arriveFrom(page("/s/website/media"));
      expect(arriveFrom(referrer)).to.equal("/");
      expect($("a").textContent).to.equal("Back to spaces");
      expect($("a").title).to.equal("Back to spaces");
      expect(arriveFrom(page("/settings"))).to.equal("/");
    }
  });
});
