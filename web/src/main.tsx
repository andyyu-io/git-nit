import { render } from "solid-js/web";
import { A as Link, Route, Router } from "@solidjs/router";
import type { ParentProps } from "solid-js";
import { ReviewList } from "./review-list";
import { Conversation, RevisionBar, ReviewPage } from "./review-page";
import { Commits } from "./commits";
import { Files } from "./files";
import { CommitPage } from "./commit-page";
import { FilePage } from "./file-page";
import { BranchesPage, BranchPage } from "./branches";
import * as links from "./links";
import * as live from "./live";
import { load as loadMe, me } from "./me";
import { load as loadRepository, repository } from "./repository";
import * as keymap from "./keymap";
import * as theme from "./theme";
import { KeyHelp } from "./help";
import { NamesPanel } from "./names-panel";
import { AuthorAvatar, AuthorName } from "./ui";
import "./style.css";
import "./themes.css";
import "./highlight.css";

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
      <NamesPanel />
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
      <Route path="/branches" component={BranchesPage} />
      <Route path="/branches/*name" component={BranchPage} />
      <Route path="/reviews/:id" component={ReviewPage}>
        <Route path="/" component={Conversation} />
        <Route path="/commits" component={Commits} />
        <Route
          path="/files/:range?"
          component={() => (
            <>
              <RevisionBar />
              <Files />
            </>
          )}
        />
      </Route>
    </Router>
  ),
  document.getElementById("root")!,
);
