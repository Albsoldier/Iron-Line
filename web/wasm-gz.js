// Cloudflare Pages only accepts files up to 25 MiB. Two of the browser build's files are bigger:
// - the engine, index.wasm (about 42 MiB): CI uploads it gzipped as index.wasm.gz (about 9 MiB);
// - the game data, index.pck (over 30 MiB since Phase 9; its GPU-compressed textures don't gzip):
//   CI uploads it in parts under 20 MiB (index.pck.000, .001, ...) and index.pck.parts, the count.
// This shim runs before the engine starts: when Godot asks for a .wasm file it downloads the .gz
// version and unpacks it; when it asks for a .pck file it downloads the parts and joins them. Godot
// gets exactly the original files either way. Without the extra files it falls back to the originals.
(function () {
  const realFetch = window.fetch.bind(window);
  const isWasm = /\.wasm(\?.*)?$/;
  const isPck = /\.pck(\?.*)?$/;

  async function wasmFromGz(input, init, url) {
    if (typeof DecompressionStream === "undefined") return realFetch(input, init); // very old browser
    const res = await realFetch(url.replace(/\.wasm(\?.*)?$/, ".wasm.gz$1"), init);
    if (!res.ok) return realFetch(input, init);
    let bytes = new Uint8Array(await res.arrayBuffer());
    // The server may already have decompressed it for us; only unpack real gzip data.
    if (bytes[0] === 0x1f && bytes[1] === 0x8b) {
      const stream = new Blob([bytes]).stream().pipeThrough(new DecompressionStream("gzip"));
      bytes = new Uint8Array(await new Response(stream).arrayBuffer());
    }
    return new Response(bytes, { status: 200, headers: { "Content-Type": "application/wasm" } });
  }

  async function pckFromParts(input, init, url) {
    const base = url.replace(/\?.*$/, "");
    const query = (url.match(/\?.*$/) || [""])[0];
    const countRes = await realFetch(base + ".parts" + query, init);
    if (!countRes.ok) return realFetch(input, init);
    const count = parseInt((await countRes.text()).trim(), 10);
    if (!(count > 0 && count < 1000)) return realFetch(input, init);
    const parts = [];
    for (let i = 0; i < count; i++) {
      const res = await realFetch(base + "." + String(i).padStart(3, "0") + query, init);
      if (!res.ok) throw new Error("Couldn't download part " + i + " of the game data (" + res.status + ")");
      parts.push(await res.blob());
    }
    const whole = new Blob(parts);
    return new Response(whole, {
      status: 200,
      headers: { "Content-Type": "application/octet-stream", "Content-Length": String(whole.size) },
    });
  }

  window.fetch = async function (input, init) {
    const url = typeof input === "string" ? input : input instanceof URL ? input.href : input.url;
    if (isWasm.test(url)) return wasmFromGz(input, init, url);
    if (isPck.test(url)) return pckFromParts(input, init, url);
    return realFetch(input, init);
  };
})();
