import { render } from "solid-js/web";
import { Route, Router } from "@solidjs/router";
import { ReviewList } from "./review-list";
import { ReviewPage } from "./review-page";
import * as live from "./live";
import "./style.css";

await live.start();

render(
  () => (
    <Router>
      <Route path="/" component={ReviewList} />
      <Route path="/reviews/:id" component={ReviewPage} />
    </Router>
  ),
  document.getElementById("root")!,
);
