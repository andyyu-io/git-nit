import { render } from "solid-js/web";
import { A as Link, Route, Router } from "@solidjs/router";
import type { ParentProps } from "solid-js";
import { ReviewList } from "./pages/review-list";
import { Conversation } from "./review/conversation";
import { PatchsetBar } from "./review/patchset-bar";
import { ReviewPage } from "./review/review-page";
import { Commits } from "./review/commits";
import { Files } from "./review/files";
import { CommitPage } from "./pages/commit-page";
import { FilePage } from "./pages/file-page";
import { IndexLogPage } from "./pages/index-log-page";
import { BranchesPage, BranchPage } from "./pages/branches";
import { HoverCard } from "./code/hover-card";
import * as links from "./lib/links";
import * as live from "./lib/live";
import { load as loadMe, me } from "./lib/me";
import { load as loadRepository, repository } from "./lib/repository";
import * as keymap from "./ui/keymap";
import * as theme from "./ui/theme";
import { KeyHelp } from "./ui/help";
import { AuthorAvatar, AuthorName } from "./ui/ui";
import "./style.css";
import "./ui/themes.css";
import "./highlight/highlight.css";

await Promise.all([live.start(), loadMe(), loadRepository(), keymap.start(), theme.start()]);

function Shell(props: ParentProps) {
  return (
    <>
      <header class="appbar">
        <Link href="/" class="brand" end>
          <span class="brand-mark">nit</span>
          git-nit
        </Link>
        <span class="repository" title={repository().path}>
          {repository().name}
        </span>
        <nav class="appbar-nav">
          <Link href="/" end activeClass="active">
            Reviews
          </Link>
          <Link href={links.branches} activeClass="active">
            Branches
          </Link>
        </nav>
        <span class={`live ${live.connected() ? "live-on" : "live-off"}`}>
          {live.connected() ? "Live" : "Disconnected"}
        </span>
        <span class="me" title="Who you act as">
          <AuthorAvatar author={me()} size={24} />
          <AuthorName author={me()} />
        </span>
      </header>
      {props.children}
      <HoverCard />
      <KeyHelp />
    </>
  );
}

render(
  () => (
    <Router root={Shell}>
      <Route path="/" component={ReviewList} />
      <Route path="/commits/:oid" component={CommitPage} />
      <Route path="/commits/:oid/files/*path" component={FilePage} />
      <Route path="/commits/:oid/index/log" component={IndexLogPage} />
      <Route path="/branches" component={BranchesPage} />
      <Route path="/branches/*name" component={BranchPage} />
      <Route path="/reviews/:id" component={ReviewPage}>
        <Route path="/" component={Conversation} />
        <Route path="/commits" component={Commits} />
        <Route
          path="/files/:range?"
          component={() => (
            <>
              <PatchsetBar />
              <Files />
            </>
          )}
        />
      </Route>
    </Router>
  ),
  document.getElementById("root")!,
);
