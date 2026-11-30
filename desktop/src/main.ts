import { mount } from "svelte";
import App from "./App.svelte";
import Presentation from "./Presentation.svelte";
import "./app.css";
import { applyTheme, loadTheme } from "./lib/theme";

applyTheme(loadTheme());

const target = document.getElementById("app");
if (!target) throw new Error("找不到 #app");

const isPresentation = new URLSearchParams(window.location.search).has("present");
const app = isPresentation ? mount(Presentation, { target }) : mount(App, { target });

export default app;
