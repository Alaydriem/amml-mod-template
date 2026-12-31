<div align="center">

<img src="./assets/readme.png" alt="__TITLE__" width="256">

# Alaydriem's __TITLE__

[![Release](https://img.shields.io/github/v/release/alaydriem/amml-__MOD__?include_prereleases)](https://github.com/alaydriem/amml-__MOD__/releases)
[![Build](https://img.shields.io/github/actions/workflow/status/alaydriem/amml-__MOD__/build.yml?branch=master&label=build)](https://github.com/alaydriem/amml-__MOD__/actions/workflows/build.yml)
[![License](https://img.shields.io/github/license/alaydriem/amml-__MOD__)](./LICENSE)
[![AMML API 3](https://img.shields.io/badge/AMML_API-3-4A90D9)](https://github.com/alaydriem/amml)

</div>

<!-- init:begin -->
> **This is the AMML mod template.** To start a new mod: click "Use this template" on GitHub, clone the new repo, then run:
>
> ```powershell
> mise trust
> mise run init --name <kebab-name> --title "<Title>" --namespace <amml|alaydriem>
> ```
>
> `--namespace` is required: `amml` for the core mods, `alaydriem` for every other mod. `init` fills in every placeholder, removes this note, and deletes itself.
<!-- init:end -->

TODO: one-line summary of the mod.

## Features

TODO

## Installation

Install it with the [AMML launcher](https://github.com/alaydriem/amml/releases/latest). The launcher also installs the AMML loader and Alaydriem's Mod Manager, which this mod needs.

## Configuration

Settings are in the mod manager panel and saved to `mods/amml/@__NAMESPACE__/__MOD__/config/config.hcl`.

TODO

## Building

Requires Windows x64, [mise](https://mise.jdx.dev), rustup and [cargo-nextest](https://nexte.st). `Cargo.toml` gets AMML and the mod manager from GitHub at a release tag; use the same tag for both. `mise run compat` and `mise run ingame` also need the AMML checkout (`../amml`), and `ingame` the mod manager checkout (`../modmanager`), next to this repo.

```powershell
mise trust
mise run preflight
mise run package
mise run test
```

`mise run package` writes `dist/@__NAMESPACE__/__MOD__/` (`__NAMESPACE_____MOD_SNAKE__.dll` and `amml.hcl`). `mise run install --instance <name>` runs `package`, then copies it into `%LOCALAPPDATA%\amml\instances\<name>\mods\amml\@__NAMESPACE__\__MOD__\`. Close the game first.

`mise run manifest` rewrites the `uses` block of `src/amml/amml.hcl` from `USES` in `src/amml/src/template_mod.rs`; a test fails when the two differ. `mise run compat --exe <exe>` checks the packaged mod in `dist/` against a game build.

## Mod lifecycle

- Listen only in `load` and `enable`. The loader refuses a listen at any other time. `disable` drops the `Listener` values; no listener runs once `disable` starts.
- A read of the game gives `None` and a call gives `Err` when the game cannot serve it (no world, the build lacks the feature). Handle both. Do not branch on the game build.
- The link to the mod manager is `ManagerLink::start_without_frame` (or `ManagerLink::start` with an egui layer) in `enable`. The link connects itself when the manager publishes its tables, and gives `LinkError::NoManager` when every mod has loaded without one. Call it on the game thread. Read the settings with `link.config::<Config>()` after `link.state()` is `Connected`.

Commit `Cargo.lock`. The release workflow updates it and fails if git does not track it.

## How to make things

One small example runs through this guide: a feature that hides the HUD. Each part adds one more way to use it. Delete this section when the mod no longer needs it.

| You want to | Read |
| --- | --- |
| React to the game | [Listen to an event](#listen-to-an-event) |
| Read or change the game | [Call a game feature](#call-a-game-feature) |
| Give the player a key or a setting | [Add a key and a setting](#add-a-key-and-a-setting) |
| Use another mod, or let it use yours | [Call another mod](#call-another-mod) |
| Put a button on a Stream Deck | [Add a Stream Deck control](#add-a-stream-deck-control) |
| Let an AI agent or a script use the mod | [Add a tool to the local API](#add-a-tool-to-the-local-api) |
| Check it without the game | [Test it](#test-it) |

`cargo doc -p amml-api --no-deps --open` shows every event, area and call. In the [AMML repo](https://github.com/alaydriem/amml), `loader/apitest` is a mod that uses most of them.

### Listen to an event

An event tells the mod that something happened: a tick, a key press, a joined world.

1. Add the event to `USES` in `src/amml/src/template_mod.rs`. With `required`, the mod does not start on a game build that lacks the event. With `optional`, the mod starts, and the listen gives `Err(ApiError::NotAvailable)`.

   ```rust
   feature "worlds" {
       required WorldJoined; // from amml_api::amml_abi
   }
   ```

2. Listen in `enable`. Keep the `Listener` in `Running`: the listener stops when the value is dropped.

   ```rust
   let joined = ctx.events().listen::<WorldJoined>(HookOrder::NORMAL, move |_event, _at| {
       log.info("world joined", &[]);
   })?;
   ```

3. Run `mise run manifest`. Do this after each change of `USES`.

The log of the mod is `amml/logs/@__NAMESPACE__/__MOD__.log` in the instance folder.

### Call a game feature

A call needs an **area**, which is a group of calls that a game build can or cannot serve. Add it to `USES`, then run `mise run manifest`:

```rust
feature "hud" {
    optional area Area::CLIENT_READ;
    optional area Area::CLIENT_HUD;
}
```

Most calls are on the `Client`, which you get from the event: `at.client()`. It is `None` when there is no client. Use it only inside the listener, and do not keep it. `ctx.supports(Area::CLIENT_HUD)` tells if the build serves an area.

`src/amml/src/hud_toggle.rs`:

```rust
use std::sync::atomic::{AtomicBool, Ordering};

use amml_api::{Client, Logger};

static ASKED: AtomicBool = AtomicBool::new(false);
static HIDDEN: AtomicBool = AtomicBool::new(false);

/// Hides and shows the HUD of the game.
pub struct HudToggle;

impl HudToggle {
    /// Asks for a change. Any thread can call it; the next tick does the work.
    pub fn ask() {
        ASKED.store(true, Ordering::Relaxed);
    }

    /// The state at the last tick. Any thread can call it.
    pub fn is_hidden() -> bool {
        HIDDEN.load(Ordering::Relaxed)
    }

    /// Call it on each `ClientTick`. Only this function calls the game.
    pub fn tick(client: &Client<'_>, log: Logger) {
        let asked = ASKED.swap(false, Ordering::Relaxed);
        let Some(mut hidden) = client.hide_hud() else {
            return; // the game cannot answer now
        };
        if asked {
            match client.set_hide_hud(!hidden) {
                Ok(()) => hidden = !hidden,
                Err(error) => log.warn("hud not changed", &[("error", &error.to_string())]),
            }
        }
        HIDDEN.store(hidden, Ordering::Relaxed);
    }
}
```

Add `mod hud_toggle;` and `pub use hud_toggle::HudToggle;` to `lib.rs`, and do the same for each new file below. Then call it from the `ClientTick` listener, which has `at` as its second argument:

```rust
if let Some(client) = at.client() {
    HudToggle::tick(&client, log);
}
```

Keys, other mods, Stream Deck buttons and tools all call `HudToggle::ask()`. Only the tick calls the game, so the call is always on the game thread.

### Add a key and a setting

Add both to `src/amml/descriptor.hcl`. The mod manager shows them in its panel and saves them.

```hcl
claim "Hud" {
  mode   = "Shared"
  reason = "Hides and shows the HUD"
}

keybind "toggle_hud" {
  label       = "Hide or show the HUD"
  default     = "F3+H"
  capability  = "Hud"
  scope       = "Global"
  config_path = "keys.toggle_hud"
}

section "keys" {
  title = "Keys"

  field "keys.toggle_hud" {
    label   = "Hide or show the HUD"
    kind    = "chord"
    default = "F3+H"
    apply   = "Live"
  }
}

section "hud" {
  title = "HUD"

  field "hud.key_enabled" {
    label   = "Use the key"
    help    = "Lets the key hide the HUD"
    kind    = "bool"
    default = true
    apply   = "Live"
  }
}
```

A key needs three parts: a `claim` for its `capability`, the `keybind`, and a `chord` field at the same `config_path`. Other field kinds are `{ int = { min = 0, max = 10, step = 1 } }`, `float`, `enum` and `color`.

Read the setting through `src/amml/src/template_config.rs`. The names are the parts of the field path:

```rust
#[derive(Debug, Default, Clone, PartialEq, Deserialize)]
#[serde(default)]
pub struct TemplateConfig {
    pub hud: HudConfig,
}

#[derive(Debug, Clone, PartialEq, Deserialize)]
#[serde(default)]
pub struct HudConfig {
    pub key_enabled: bool,
}

impl Default for HudConfig {
    fn default() -> Self {
        Self { key_enabled: true }
    }
}
```

Handle the key in the event loop of `TemplateMod::tick`. `KeybindPhase` is in `amm_core::structs::event`.

```rust
match event {
    ModEvent::SettingsChanged { .. } => *config = None,
    // `action` is the place of the keybind in descriptor.hcl, from 0
    ModEvent::Keybind { action: 0, phase: KeybindPhase::Pressed }
        if config.as_ref().is_some_and(|config| config.hud.key_enabled) =>
    {
        HudToggle::ask();
    }
    _ => {}
}
```

### Call another mod

Mods call each other through a **table**: a struct of functions that one mod publishes under a name.

**To offer a table**, write it in `src/amml/src/hud_table.rs`:

```rust
use amml_api::Provided;

use crate::HudToggle;

/// The functions other mods can call.
#[repr(C)]
pub struct HudTable {
    pub size: u32,
    pub version: u32,
    pub is_hidden: extern "C" fn() -> u8,
    pub toggle: extern "C" fn(),
}

// SAFETY: `HudTable` is `#[repr(C)]` and starts with `size: u32, version: u32`.
#[allow(unsafe_code)]
unsafe impl Provided for HudTable {
    const NAME: &'static str = "__NAMESPACE__.__MOD__";
    const MAJOR: u16 = 1;
    const MINOR: u16 = 0;
}

impl HudTable {
    pub const TABLE: Self =
        Self { size: size_of::<Self>() as u32, version: 1, is_hidden: Self::is_hidden, toggle: Self::toggle };

    extern "C" fn is_hidden() -> u8 {
        u8::from(HudToggle::is_hidden())
    }

    extern "C" fn toggle() {
        HudToggle::ask();
    }
}
```

Publish it in `enable`, as the last step that can fail. The table must be a `static`:

```rust
static HUD_TABLE: HudTable = HudTable::TABLE;

ctx.registry().provide(&HUD_TABLE)?;
```

- Another mod can call the functions from any thread, also after `disable`. Do not call the game in them, and do not let them panic: a panic there ends the game.
- Add new fields only at the end, and raise `MINOR`. For any other change, raise `MAJOR`.

**To call a table**, the other mod needs the same struct and the same `Provided` block. Copy them, or put them in a small crate that both mods use. Do not depend on the mod crate itself, because it exports the entry functions of a mod. Then:

```rust
if let Some(hud) = ctx.registry().require::<HudTable>() {
    (hud.toggle)();
}
```

- `require` gives `None` when the other mod is not installed, is disabled or is too old. The mod must work without it.
- Ask each time, as above, and do not keep the table. If you must keep it, drop it when `ProviderGone` names it.
- All mods are ready at `ModsLoaded`. In `enable`, the other mod can still be missing.

### Add a Stream Deck control

**The short way needs no code.** Each keybind with `scope = "Global"` is also a Stream Deck button. Its name must be 1 to 32 characters of `a-z`, `0-9` and `_`. The button shows `icon.png` of the mod.

**To show a state**, such as on/off or a text, publish a control. A control with the id of a keybind replaces the button of that keybind.

`src/amml/src/deck_controls.rs`:

```rust
use amm_client::control::{ControlId, ControlKind, ControlSet, ControlSpec, ControlState, ControlText};
use amm_client::link::ManagerLink;

use crate::HudToggle;

/// The Stream Deck controls of the mod.
pub struct DeckControls {
    set: ControlSet,
}

impl DeckControls {
    const HUD: usize = 0; // the place in SPECS

    const SPECS: [ControlSpec; 1] = [ControlSpec {
        accent: Some("#4A90D9"),
        // icon: Some(include_str!("../icons/hud.svg")),
        ..ControlSpec::new("toggle_hud", "HUD", ControlKind::Toggle)
    }];

    /// Call it on each tick. It sends only what changed.
    pub fn sync(&mut self, link: &ManagerLink, in_game: bool) {
        let hidden = HudToggle::is_hidden();
        let text = ControlText::new(format_args!("{}", if hidden { "Hidden" } else { "Shown" }));
        self.set.sync(link, &[ControlState { on: !hidden, text, available: in_game }]);
    }

    /// Call it for each `ModEvent::Control`. `step` is -1 or 1 for a `Stepper`, else 0.
    pub fn press(&self, control: u16, _step: i8) {
        if self.set.action(ControlId(control)) == Some(Self::HUD) {
            HudToggle::ask();
        }
    }
}

impl Default for DeckControls {
    fn default() -> Self {
        Self { set: ControlSet::new(&Self::SPECS) }
    }
}
```

Connect it in `template_mod.rs`:

1. In `enable`, make `let mut deck = DeckControls::default();` and move it into the tick listener.
2. In the event loop of `tick`, add `ModEvent::Control { control, step } => deck.press(control, step),`.
3. After the loop, call `deck.sync(&link, in_game)`. For `in_game`, use `client.world_active() == Some(true)`.

| Kind | On the deck |
| --- | --- |
| `Button` | One action |
| `Toggle` | On or off, from `ControlState::on` |
| `Stepper` | Two keys, down and up. `step` is -1 or 1 |

An icon is SVG text of at most 8 KiB. `icon_on` is the icon for "on", or for "up" on a `Stepper`. The state text is at most 16 characters.

**To see it on the deck:**

1. Install the AMML plugin (`com.alaydriem.amml.streamdeck.streamDeckPlugin`). It needs Stream Deck 7.1 or later.
2. In the AMML launcher settings, open **Stream Deck**, switch on **Stream Deck access** and copy the pairing text.
3. In the Stream Deck app, put **AMML Control** on a key and paste the text in **Pairing**. You do this one time.
4. Start the game with the mod, then choose the control in the **Control** list. The plugin needs no update for a new control.

### Add a tool to the local API

The mod manager runs a local API at `http://127.0.0.1:28250`. AI agents use the MCP endpoint `/mcp`, and `/docs` lists the HTTP routes. A mod adds its own tools to it.

Add `schemars = "=1.2.3"` to `[workspace.dependencies]` in `Cargo.toml`, and `schemars.workspace = true` to `src/amml/Cargo.toml`.

`src/amml/src/hud_tools.rs`:

```rust
use std::sync::{Arc, Mutex, PoisonError};

use amm_client::hub::{AmmHubTable, HubError, HubRegistrar, HubReply, HubSdkError, HubTool};
use amml_api::{Provided, Registry};
use schemars::JsonSchema;
use serde::{Deserialize, Serialize};

use crate::HudToggle;

#[derive(Deserialize, JsonSchema)]
pub struct ToggleHudArgs {}

#[derive(Serialize)]
pub struct ToggleHudReply {
    was_hidden: bool,
}

pub struct ToggleHudTool;

impl HubTool for ToggleHudTool {
    type Args = ToggleHudArgs;
    type Reply = ToggleHudReply;
    const NAME: &'static str = "toggle_hud";
    const DESCRIPTION: &'static str = "Hide or show the HUD.";

    // Not the game thread: ask for the work, do not call the game here
    fn call(&self, _args: ToggleHudArgs) -> Result<HubReply<ToggleHudReply>, HubError> {
        let was_hidden = HudToggle::is_hidden();
        HudToggle::ask();
        Ok(HubReply::Json(ToggleHudReply { was_hidden }))
    }
}

/// The tools of the mod in the hub of the mod manager.
#[derive(Default)]
pub struct HudTools {
    registrar: Mutex<Option<HubRegistrar>>,
}

impl HudTools {
    /// Call it in `enable` and on `ProviderReady`.
    pub fn open(&self, registry: &Registry) -> Result<(), HubSdkError> {
        let mut held = self.registrar.lock().unwrap_or_else(PoisonError::into_inner);
        if held.is_some() || registry.require::<AmmHubTable>().is_none() {
            return Ok(());
        }
        let registrar = HubRegistrar::open(registry, "__MOD_SNAKE__")?;
        if let Err(error) = registrar.tool(Arc::new(ToggleHudTool)) {
            registrar.close();
            return Err(error);
        }
        *held = Some(registrar);
        Ok(())
    }

    /// Call it on `ProviderGone`. The hub is going, so this does not call it.
    pub fn gone(&self, table: Option<&str>) {
        if table == Some(AmmHubTable::NAME)
            && let Some(registrar) = self.registrar.lock().unwrap_or_else(PoisonError::into_inner).take()
        {
            registrar.forget();
        }
    }

    /// Call it in `disable`.
    pub fn close(&self) {
        if let Some(registrar) = self.registrar.lock().unwrap_or_else(PoisonError::into_inner).take() {
            registrar.close();
        }
    }
}
```

Connect it in `enable`, and keep `tools` and `hub` in `Running`:

```rust
let tools = Arc::new(HudTools::default());
let (registry, ready, gone) = (ctx.registry(), Arc::clone(&tools), Arc::clone(&tools));
let open = move |tools: &HudTools| {
    if let Err(error) = tools.open(&registry) {
        log.warn("tools not registered", &[("error", &error.to_string())]);
    }
};
open(&tools);
let hub = [
    ctx.events().listen::<ProviderReady>(HookOrder::NORMAL, move |_, _| open(&ready))?,
    ctx.events().listen::<ProviderGone>(HookOrder::NORMAL, move |event, _| gone.gone(event.name()))?,
];
```

`event.name()` needs `amml_api::ProviderGoneExt`. In `disable`, call `running.tools.close()` before you drop `running`.

The tool is now `__MOD_SNAKE___toggle_hud`. For a plain HTTP route, implement `HubRoute` and register it with `registrar.route(...)`: it is served at `/mods/__MOD_SNAKE__<PATH>`.

### Test it

The tests run the mod against a fake game and a fake manager. Put this in `src/amml/tests/hud.rs`, and add `mod hud;` to `tests/integration.rs`:

```rust
use __NAMESPACE_____MOD_SNAKE__::TemplateMod;
use amm_client::test_support::{FakeControlsTable, FakeTable};
use amml_api::Area;
use amml_api::amml_abi::ClientTick;
use amml_api::testing::{FakeClient, FakeGame};

fn tick(fake: &FakeGame) {
    fake.raise_with_client(&mut ClientTick { header: FakeGame::header::<ClientTick>() });
}

#[test]
fn a_stream_deck_press_hides_the_hud() {
    let fake = FakeTable::game();
    fake.offer::<ClientTick>();
    fake.offer_area(Area::CLIENT_READ);
    fake.offer_area(Area::CLIENT_HUD);
    fake.set_client(FakeClient { local_player: true, world_active: true, ..FakeClient::default() });
    FakeTable::provide(&fake.ctx()).unwrap();
    FakeControlsTable::provide(&fake.ctx()).unwrap();
    fake.load::<TemplateMod>().unwrap();
    fake.enable::<TemplateMod>().unwrap();
    fake.open_gate();
    tick(&fake);

    FakeControlsTable::press(FakeControlsTable::id_of("toggle_hud").unwrap(), 0);
    tick(&fake);

    assert_eq!(fake.client_writes(), ["hide_hud=true"]);
}
```

- `FakeTable::push_event(ModEvent::Keybind { action: 0, phase: KeybindPhase::Pressed })` presses the key.
- `FakeHubTable::provide(&fake.ctx())` adds the local API, and `FakeHubTable::call_tool("__MOD_SNAKE___toggle_hud", "{}")` calls the tool.
- `fake.ctx().registry().require::<HudTable>()` calls the mod as another mod does.

Run `mise run test`. Then use `mise run install --instance <name>` to try it in the game.

## License

BSD 3-Clause. Copyright (c) 2026 Charles R. Portwood II. See [LICENSE](./LICENSE).
