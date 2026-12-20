import { render } from "solid-js/web";
import { Route, Router } from "@solidjs/router";
import { ReviewList } from "./review-list";
import { Conversation, ReviewPage } from "./review-page";
import { Commits } from "./commits";
import { Files } from "./files";
import * as live from "./live";
import "./style.css";

await live.start();

render(
  () => (
    <Router>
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
