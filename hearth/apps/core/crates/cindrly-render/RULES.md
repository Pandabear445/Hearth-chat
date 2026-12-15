# cindrly-render: where the port differs from the web client, and why

cindrly-render ports `public/js/markdown.js`, `linkpreview.js` (the reader's side), `attachments.js cleanFiles` (through
cindrly-crypto), `disappear.js cleanX/deadline`, `binding.js bindingOf/photoOf/checkBinding` (through cindrly-crypto)
and `secure.js cleanPoll`. `apps/vectors/gen-render.mjs` runs the real files; `tests/vectors.rs` must match every case:
markdown.js's HTML byte for byte, Chromium's tree of that HTML node for node, everything else as JSON values.

Differences on purpose (M4 spec §6.3 says "none in M4"; these are representation only, never a different decision):

1. **Lone surrogates.** A Rust string cannot hold half a UTF-16 pair. Where JavaScript keeps one (a `slice` that cuts a
   pair, input with a lone half), the port has U+FFFD, which is what `toWellFormed()` gives. Dart strings reach Rust
   as UTF-8 already, so the app never sees the difference. The vectors are made from well-formed inputs and outputs.
2. **A tree, not HTML.** The app never parses or shows HTML. `Rendered.template` is markdown.js's string with the atoms
   (code, links, mentions, emoji, timestamps) still stashed; `tree.rs` reads it into the tree a browser builds,
   including the HTML parser's handling of overlapping formatting (`*a __b* c__`) and its dropping of NUL characters.
3. **Words for timestamps, names for ids.** Role, channel and emoji ids and `<t:…>` times are nodes; Dart writes them
   (unknown channel `#unknown-channel`, unknown role `@deleted-role`, unknown emoji `:name:`), as markdown.js's resolvers
   and `formatStamp` do. The vectors use fixed resolvers and a fixed Intl so both sides write the same text.
4. **readableText's passes** run on the text the earlier passes left, not on names they put in (a channel named
   `<@&…>` would be read as a role mention by the web; channel names cannot hold `<`).
5. **cleanX's choices** start from the built-in timers each time (`setChoices` keeps the previous list when given an
   unusable one; in the web client that previous list is the built-in one, as here).
6. **`newer_version`** is always false: no payload field declares a format version yet. Unknown ciphertext prefixes
   are caught by `classify_ciphertext` before opening.
7. **`origin` for link previews** is not in the FFI's `PayloadCtx` (SHELL fixed that signature in phase A), so the
   app passes no origin and a preview of a link to this server itself is kept; it is never fetched (readers never
   fetch for previews). Requested from SHELL in `docs/native-design/m4-status-messages.md`.

The link filter (`safe_link`) has no JavaScript counterpart: the web relies on the browser. Its rules are spec §6.4.
