import { render } from "solid-js/web";
import { A as Link, Route, Router } from "@solidjs/router";
import type { ParentProps } from "solid-js";
import { ReviewList } from "./review-list";
import { Conversation, ReviewPage } from "./review-page";
import { Commits } from "./commits";
import { Files } from "./files";
import * as live from "./live";
import "./style.css";
import "./theme.css";

await live.start();

function Shell(props: ParentProps) {
  return (
    <>
      <header class="appbar">
        <Link href="/" class="brand" end>
          <span class="brand-mark">nit</span>
          git-nit
        </Link>
        <span class={`live ${live.connected() ? "live-on" : "live-off"}`}>
          {live.connected() ? "Live" : "Disconnected"}
        </span>
      </header>
      {props.children}
    </>
  );
}

render(
  () => (
    <Router root={Shell}>
      <Route path="/" component={ReviewList} />
      <Route path="/reviews/:id" component={ReviewPage}>
        <Route path="/" component={Conversation} />
        <Route path="/commits" component={Commits} />
        <Route path="/files" component={Files} />
      </Route>
    </Router>
  ),
  document.getElementById("root")!,
);
