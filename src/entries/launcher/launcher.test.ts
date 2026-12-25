import { act, createElement } from "react";
import { createRoot, type Root } from "react-dom/client";
import { afterEach, beforeEach, expect, it, vi } from "vitest";
import { installTauriMock } from "@/dev/mock-tauri";
import { Launcher } from "./launcher";

// jsdom has no layout to size the window from
vi.mock("./use-launcher-autosize", () => ({
	useLauncherAutosize: () => ({
		frameRef: { current: null },
		panelRef: { current: null },
	}),
}));

let root: Root;

beforeEach(async () => {
	vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
	vi.stubGlobal("__TAURI_EVENT_PLUGIN_INTERNALS__", {
		unregisterListener() {},
	});
	installTauriMock();
	const container = document.body.appendChild(document.createElement("div"));
	root = createRoot(container);
	await act(async () => root.render(createElement(Launcher)));
});

afterEach(async () => {
	await act(async () => root.unmount());
	document.body.replaceChildren();
	vi.unstubAllGlobals();
});

function byText(text: string) {
	const found = [...document.querySelectorAll("div, span")].find(
		(el) => el.childElementCount === 0 && el.textContent === text,
	);
	if (!found) throw new Error(`nothing reads "${text}"`);
	return found;
}

// jsdom never moves focus on a press, so this does what a browser does by default
async function click(target: Element) {
	await act(async () => {
		const init = { bubbles: true, cancelable: true };
		if (target.dispatchEvent(new MouseEvent("mousedown", init))) {
			(document.activeElement as HTMLElement).blur();
		}
		target.dispatchEvent(new MouseEvent("click", init));
	});
}

async function press(key: string) {
	await act(async () => {
		document.activeElement?.dispatchEvent(
			new KeyboardEvent("keydown", { key, bubbles: true, cancelable: true }),
		);
	});
}

async function openMenuByMouse(project: string) {
	let el: Element | null = byText(project);
	while (el && !el.querySelector('[aria-label="Open actions"]')) {
		el = el.parentElement;
	}
	const button = el?.querySelector('[aria-label="Open actions"]');
	if (!button) throw new Error(`${project} has no actions button`);
	await click(button);
}

it.each([
	["pinned card", "studio-web"],
	["row", "portfolio"],
])("a menu opened by mouse from a %s takes the keyboard", async (_, project) => {
	await openMenuByMouse(project);
	await press("ArrowDown");
	await press("Enter");
	expect(byText("Open With")).toBeTruthy();
});

it("a submenu opened by mouse takes the keyboard", async () => {
	await openMenuByMouse("portfolio");
	await click(byText("Set Color…"));
	await press("ArrowLeft");
	expect(byText("Set Color…")).toBeTruthy();
});
