const realFetch = window.fetch;
let mounted = null;

export const mount = (html, prepare = () => {}) => {
  mounted = document.createElement("div");
  mounted.innerHTML = `
    <div id="toast"></div>
    <template id="toast-failed"><div role="alert">The server could not be reached.</div></template>
    <template id="toast-done"><div role="status"></div></template>
    ${html}`;
  document.body.append(mounted);
  prepare();
  nagi.init(mounted);
};

export const unmount = () => {
  window.fetch = realFetch;
  if (!mounted) return;
  nagi.destroy(mounted);
  mounted.remove();
  mounted = null;
};

export const $ = (selector) => mounted.querySelector(selector);

export const toast = () => $("#toast").textContent.trim();

export const refusal = (status, message) => ({ status, html: `<div id="toast"><div role="alert">${message}</div></div>` });

const fields = (entries) => {
  const data = {};
  for (const [name, value] of entries) data[name] = name in data ? [data[name], value].flat() : value;
  return data;
};

export const answering = (answer) => {
  const requests = [];
  window.fetch = async (url, { method, body }) => {
    const { pathname, searchParams } = new URL(url, "http://koya.test");
    const request = { method, path: pathname, data: fields(body ?? searchParams) };
    requests.push(request);
    const { status = 200, html = "" } = (await answer(request)) ?? {};
    return new Response(html, { status });
  };
  return requests;
};

export const unreachable = () => {
  throw new TypeError("Failed to fetch");
};

export const until = async (holds) => {
  while (!holds()) await new Promise((resolve) => setTimeout(resolve, 1));
};

export const fill = (input, ...files) => {
  const transfer = new DataTransfer();
  for (const file of files) transfer.items.add(file);
  input.files = transfer.files;
};

export const changed = (el) => el.dispatchEvent(new Event("change", { bubbles: true }));
