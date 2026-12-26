import { test } from "node:test";
import assert from "node:assert/strict";
import { toHtml } from "./to-html.ts";

/** The HTML of some Markdown, with each run of whitespace as one space. */
const html = (source: string) => toHtml(source, "").replace(/\s+/g, " ").trim();

test("comments are dropped, in a line, over blank lines and unended", () => {
  assert.equal(html("a <!-- b --> c"), "<p>a c</p>");
  assert.equal(html("<!-- What does this\n\nchange? -->\n\nA fix."), "<p>A fix.</p>");
  assert.equal(html("A fix.\n\n<!-- never ended\n\n<b>x</b>"), "<p>A fix.</p>");
  assert.equal(html("<div><!-->kept</div>"), "<p> kept </p>");
});

test("plain tags are dropped and their text kept", () => {
  assert.equal(html("H<sub>2</sub>O and x<SUP class='a'>2</SUP >"), "<p>H2O and x2</p>");
  assert.equal(html('<div align="center">\n<p>Hello</p>\n</div>'), "<p> Hello </p>");
});

test("tags that break a line keep the words on each side apart", () => {
  assert.equal(html("a<br>b<br/>c<br />d"), "<p>a b c d</p>");
  assert.equal(html("<ul><li>a</li><li>b</li></ul>"), "<p> a b </p>");
});

test("a block with nothing left in it draws nothing", () => {
  assert.equal(html("<div>\n</div>\n\na"), "<p>a</p>");
});

test("Markdown between tags is still Markdown", () => {
  assert.equal(
    html("<details>\n<summary>More</summary>\n\n**bold**\n\n</details>"),
    "<p> More </p> <p><strong>bold</strong></p>",
  );
  assert.equal(html("<b>**bold** `x`</b>"), "<p><strong>bold</strong> <code>x</code></p>");
});

test("the markers of a quote around HTML aren't in its text", () => {
  assert.equal(html("> <div>\n> a\n> </div>"), "<blockquote> <p> a </p> </blockquote>");
});

test("tags in code stay as they are", () => {
  assert.equal(html("`<br> <!-- a -->`"), "<p><code>&lt;br&gt; &lt;!-- a --&gt;</code></p>");
  assert.equal(html("```\n<img src=x>\n```"), "<pre><code>&lt;img src=x&gt; </code></pre>");
  assert.equal(html("    <p>a</p>"), "<pre><code>&lt;p&gt;a&lt;/p&gt; </code></pre>");
});

test("an image is one as Markdown makes it, with only its address and description", () => {
  const image = '<p><img src="https://a.b/c.png?d=1&amp;e=2" alt="a &quot;b&quot; &gt; c"></p>';
  assert.equal(html(`<img width="3" src="https://a.b/c.png?d=1&e=2" alt='a "b" > c' onerror="x()">`), image);
  assert.equal(html(`<img alt='a "b" > c' src="https://a.b/c.png?d=1&amp;e=2" src="https://second"/>`), image);
  assert.equal(html("<div><img src=https://a.b/c.png></div>"), '<p> <img src="https://a.b/c.png" alt=""> </p>');
});

test("an image keeps no address that isn't on the web", () => {
  const addresses = [
    "javascript:alert(1)",
    " JavaScript:alert(1)",
    "java&#115;cript:alert(1)",
    "java\nscript:alert(1)",
    "data:text/html,a",
    "//a.b/c.png",
    "c.png",
    "",
  ];
  for (const src of addresses) assert.equal(html(`<img src="${src}" alt="a">`), '<p><img src="" alt="a"></p>');
  assert.equal(html("<img>"), '<p><img src="" alt=""></p>');
});

test("other tags stay as text", () => {
  assert.equal(html("a <script>alert(1)</script>"), "<p>a &lt;script&gt;alert(1)&lt;/script&gt;</p>");
  assert.equal(html("<script>\nalert('<p>')\n</script>"), "<p>&lt;script&gt; alert(' ') &lt;/script&gt;</p>");
  assert.equal(
    html('<a href="javascript:x()" title="&amp;">y</a>'),
    "<p>&lt;a href=&quot;javascript:x()&quot; title=&quot;&amp;amp;&quot;&gt;y&lt;/a&gt;</p>",
  );
  assert.equal(html("a Vec<T> b"), "<p>a Vec&lt;T&gt; b</p>");
  assert.equal(html("<svg onload=x()>"), "<p>&lt;svg onload=x()&gt;</p>");
});

test("a quoted attribute can have what looks like a tag's end", () => {
  assert.equal(html('<div title="a>b<img src=x onerror=y()>">c</div>'), "<p> c </p>");
  assert.equal(html("<div title='\"><script>'>c</div>"), "<p> c </p>");
});

test("tags put together from what is left of others are text", () => {
  assert.equal(html("<div><<b>script>alert(1)<</b>/script></div>"), "<p> &lt;script&gt;alert(1)&lt;/script&gt; </p>");
  assert.equal(html("<div>&lt;script&gt; &amp;lt; a & b</div>"), "<p> &lt;script&gt; &amp;lt; a &amp; b </p>");
  assert.equal(html("<div><scr<!-- -->ipt></div>"), "<p> &lt;script&gt; </p>");
});

test("a tag that never ends is text", () => {
  assert.equal(html('<div class="a'), "<p>&lt;div class=&quot;a</p>");
  assert.equal(html('<div>\n<img src="https://a.b" onerror=x()'), "<p> &lt;img src=&quot;https://a.b&quot; onerror=x()</p>");
  assert.equal(html("a <b c"), "<p>a &lt;b c</p>");
});

test("HTML in an image's description stays in its attribute", () => {
  assert.equal(
    html('![a <b title="c">d</b> <img src="https://x" alt="e&quot; f">](https://a.b)'),
    '<p><img src="https://a.b" alt="a d e&quot; f" /></p>',
  );
  assert.equal(html('![<i onclick="x">](https://a.b)'), '<p><img src="https://a.b" alt="" /></p>');
});

test("many unended tags are read in good time", () => {
  const started = Date.now();
  for (const part of ["<p ", "<p '", '<p "', "<!--", "<p a='", "<"]) toHtml(`<div>${part.repeat(20_000)}`, "");
  toHtml(`<div>\n<${"a".repeat(60_000)}`, "");
  assert.ok(Date.now() - started < 2000);
});
