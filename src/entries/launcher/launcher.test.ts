import { act, createElement } from "react";
import { createRoot, type Root } from "react-dom/client";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { installTauriMock } from "@/dev/mock-tauri";
import * as api from "@/lib/api";
import { Launcher } from "./launcher";

// jsdom has no layout to size the window from
vi.mock("./use-launcher-autosize", () => ({
	useLauncherAutosize: () => ({
		frameRef: { current: null },
		panelRef: { current: null },
	}),
}));

const shown = vi.hoisted(() => new Set<() => void>());

vi.mock("@/lib/api", async (importOriginal) => {
	const real = await importOriginal<typeof import("@/lib/api")>();
	return {
		...real,
		launchProject: vi.fn(() => Promise.resolve()),
		onEvent: (name: string, handler: () => void) => {
			if (name !== real.EVENT_LAUNCHER_SHOWN)
				return real.onEvent(name, handler);
			shown.add(handler);
			return Promise.resolve(() => shown.delete(handler));
		},
	};
});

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

it.each([
	"pointerup",
	"pointercancel",
])("a pinned card drag that ends with %s keeps the text caret", async (end) => {
	// jsdom has no layout, so every drop lands on the first card
	const card = byText("studio-web").closest('[role="button"]');
	if (!card) throw new Error("studio-web has no card");
	const point = (type: string, x: number) =>
		act(async () => {
			const init = { bubbles: true, cancelable: true, clientX: x };
			// jsdom has no PointerEvent
			const event = new MouseEvent(type, init);
			card.dispatchEvent(Object.assign(event, { isPrimary: true }));
		});
	await point("pointerdown", 0);
	await point("pointermove", 10);
	expect(card.getAttribute("aria-pressed")).toBe("true");
	await point(end, 10);

	expect(card.getAttribute("aria-pressed")).not.toBe("true");
	const input = document.querySelector('[aria-label="Search projects"]');
	expect(document.activeElement).toBe(input);
	expect(document.getSelection()?.anchorNode).toBe(input);
});

describe("cursor selection", () => {
	// delivers what a browser does for a cursor at a screen position: boundary events when the
	// element under it changes, then a move, whether or not the cursor itself went anywhere
	const cursor = {
		x: 0,
		y: 0,
		windowTop: 0,
		over: null as Element | null,
		deliver(to: Element | null) {
			const from = this.over;
			this.over = to;
			const fire = (target: Element, type: string, related: Element | null) => {
				const init = {
					bubbles: true,
					screenX: this.x,
					screenY: this.y,
					clientX: this.x,
					clientY: this.y - this.windowTop,
					relatedTarget: related,
				};
				// jsdom has no PointerEvent
				target.dispatchEvent(new MouseEvent(`pointer${type}`, init));
				target.dispatchEvent(new MouseEvent(`mouse${type}`, init));
			};
			act(() => {
				if (from !== to) {
					if (from?.isConnected) fire(from, "out", to);
					if (to) fire(to, "over", from);
				}
				if (to) fire(to, "move", null);
			});
		},
		moveBy(pixels: number, to: Element | null) {
			this.y += pixels;
			this.deliver(to);
		},
	};

	function type(query: string) {
		act(() => {
			const input = document.activeElement as HTMLInputElement;
			// React wraps the value setter and drops the input event as unchanged, so call the native one
			Object.getOwnPropertyDescriptor(
				HTMLInputElement.prototype,
				"value",
			)?.set?.call(input, query);
			input.dispatchEvent(new Event("input", { bubbles: true }));
		});
	}

	const reveal = () =>
		act(async () => {
			for (const handler of shown) handler();
		});

	async function openedWithEnter() {
		vi.mocked(api.launchProject).mockClear();
		await press("Enter");
		return vi.mocked(api.launchProject).mock.calls[0]?.[0];
	}

	beforeEach(async () => {
		Element.prototype.scrollIntoView = () => {};
		Object.assign(cursor, { x: 300, y: 300, windowTop: 100, over: null });
		await reveal();
	});

	it.each([
		["pinned cards", "", "atlas-api", "p-atlas"],
		["recent projects", "", "notes-app", "p-notes"],
		["search results", "dev", "notes-app", "p-notes"],
	])("%s: ignores a resting cursor until it moves within the row", async (_, query, name, id) => {
		if (query) type(query);
		const top = await openedWithEnter();
		expect(top).not.toBe(id);

		cursor.deliver(byText(name));
		expect(await openedWithEnter()).toBe(top);

		cursor.moveBy(1, byText(name));
		expect(await openedWithEnter()).toBe(id);
	});

	it("keeps the first result when typing puts another row under the cursor", async () => {
		cursor.deliver(byText("atlas-api"));
		cursor.moveBy(1, byText("atlas-api"));
		expect(await openedWithEnter()).toBe("p-atlas");

		type("dev");
		const top = await openedWithEnter();
		expect(top).not.toBe("p-notes");
		cursor.deliver(byText("notes-app"));
		expect(await openedWithEnter()).toBe(top);
	});

	it("keeps the selection when the list scrolls under the cursor", async () => {
		cursor.deliver(byText("portfolio"));
		cursor.moveBy(1, byText("portfolio"));
		cursor.deliver(byText("notes-app"));
		expect(await openedWithEnter()).toBe("p-portfolio");
	});

	it("ignores new window coordinates when the window moves under the cursor", async () => {
		cursor.deliver(byText("atlas-api"));
		cursor.windowTop -= 40;
		cursor.deliver(byText("portfolio"));
		expect(await openedWithEnter()).toBe("p-studio");
	});

	it("ignores movement made outside the window or while it was hidden", async () => {
		cursor.deliver(byText("atlas-api"));
		cursor.deliver(null);
		cursor.moveBy(50, byText("portfolio"));
		expect(await openedWithEnter()).toBe("p-studio");

		await reveal();
		cursor.moveBy(50, byText("notes-app"));
		expect(await openedWithEnter()).toBe("p-studio");
	});

	it("keeps an arrow key selection until the cursor moves", async () => {
		cursor.deliver(byText("notes-app"));
		await press("ArrowRight");
		cursor.deliver(byText("portfolio"));
		expect(await openedWithEnter()).toBe("p-jump");

		cursor.moveBy(1, byText("portfolio"));
		expect(await openedWithEnter()).toBe("p-portfolio");
	});
});
