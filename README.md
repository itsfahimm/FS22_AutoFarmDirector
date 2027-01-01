# FS22 Auto Farm Director

![Farming Simulator 22](https://img.shields.io/badge/Game-Farming%20Simulator%2022-4CAF50?style=flat-square)
![Language](https://img.shields.io/badge/Language-Lua-2C2D72?style=flat-square&logo=lua&logoColor=white)
![ModDesc](https://img.shields.io/badge/ModDesc-v80-orange?style=flat-square)
![License](https://img.shields.io/badge/License-MIT-blue?style=flat-square)
![Status](https://img.shields.io/badge/Status-In%20Development-yellow?style=flat-square)

An autonomous **AI Farm Director** Lua mod for **Farming Simulator 22**. Instead of micromanaging every tractor, harvester, and field one by one, **Auto Farm Director** acts as the central brain of your farm—scanning fields and seasons, assigning idle vehicles to the right jobs, and helping automate your entire farm lifecycle with a simple **ON / OFF** toggle.

---

## Core Vision

> Flip **ON** and let the director run your farm: scan fields → pick the right seasonal crop → dispatch fieldwork → harvest → manage supplies & expansion.

- **Single Brain Architecture:** Decides *what* needs to be done and *which* vehicle should do it, dispatching to FS22's built-in `AIJob` system (and optionally integrating with **Courseplay** / **AutoDrive**).
- **Zero-Micromanagement Toggle:** Simple in-game keybind / HUD panel to turn automation **ON / OFF** and monitor active tasks.
- **Season-Aware:** Reads the in-game calendar to plant and harvest crops in the right month automatically.
- **Safe & Modular:** Built phase-by-phase so every subsystem is testable in-game before moving to the next.

---

## Roadmap

- [x] **Phase 1 — Mod Skeleton & Scanner**
  - `modDesc.xml` + `AutoFarmDirector.lua` entry point
  - ON/OFF toggle keybind (`Alt + F`), HUD toggle (`Alt + H`), Manual scan (`Alt + S`) & minimal status overlay (HUD)
  - Modular feature toggles in `Config.lua` (Harvest, Cultivate, Seed, Fertilize, Weed, Seasonal Planting, Auto-Sell, Auto-Buy Vehicles, Auto-Buy Land, Courseplay Bridge)
  - Live scanner for owned fields, crop growth states, fertilization/weed status, current month, and owned vehicles
- [ ] **Phase 2 — Autonomous Fieldwork Dispatcher**
  - Match idle tractors/harvesters/implements to pending field tasks
  - Priority queue: **Harvest → Cultivate → Seed → Fertilize → Weed**
  - Dispatch via native FS22 `AIJob` (with Courseplay hook planned)
- [ ] **Phase 3 — Smart Seasonal Planning**
  - Automatic crop selection per month based on owned implements & market prices
  - Multi-field scheduling and collision/conflict avoidance (one active job per field)
- [ ] **Phase 4 — Logistics & Supply Automation**
  - Automatic seed/fertilizer/lime refill strategy (helper buy or station routing)
  - Harvester unloading & grain selling/silo storage integration
- [ ] **Phase 5 — Autonomous Expansion (Optional Modules)**
  - Configurable auto-purchase of vehicles/implements when missing a required tool
  - Configurable auto-purchase of adjacent farmlands when cash threshold is met
  - Optional animal care & production chain monitoring
- [ ] **Phase 6 — Config UI & Persistence**
  - Clean in-game settings panel to toggle each automation module individually
  - Save/load director state & rules per savegame XML

---

## Planned Project Structure

```text
FS22_AutoFarmDirector/
├── modDesc.xml                  # FS22 mod manifest (descVersion="80")
├── icon.dds                     # Mod icon (planned)
├── scripts/
│   ├── AutoFarmDirector.lua     # Main mod entry point & mission lifecycle hooks
│   ├── core/
│   │   ├── FieldScanner.lua     # Scans fields, crops, growth, weeds, fertilizer
│   │   ├── VehicleRegistry.lua  # Tracks owned vehicles, implements, and idle status
│   │   ├── TaskQueue.lua        # Priority queue & field lock manager
│   │   └── Config.lua           # Per-savegame settings persistence
│   ├── dispatchers/
│   │   ├── NativeAIDispatcher.lua
│   │   └── CourseplayBridge.lua # Optional Courseplay integration
│   ├── managers/
│   │   ├── SeasonManager.lua    # Crop calendar & selection logic
│   │   ├── SupplyManager.lua    # Seeds, fertilizer, fuel & lime handling
│   │   └── EconomyManager.lua   # Auto buy land/vehicles & selling thresholds
│   └── ui/
│       └── DirectorHUD.lua      # Minimal ON/OFF status overlay
├── build.bat                    # Packages the mod into FS22_AutoFarmDirector.zip
├── .gitignore
├── LICENSE
└── README.md
```

---

## Development Setup

1. Clone this repository:
   ```bash
   git clone https://github.com/itsfahimm/FS22_AutoFarmDirector.git
   ```
2. Install **Farming Simulator 22** (PC).
3. Run `build.bat` to package and copy `FS22_AutoFarmDirector.zip` directly into your `mods` folder:
   ```text
   Documents\My Games\FarmingSimulator2022\mods\
   ```
4. Enable **Auto Farm Director** in the in-game Mods screen when loading your savegame.
5. Check `log.txt` in your FS22 user folder for `[AutoFarmDirector]` debug output.

---

## Contributing

This project is open source under the **MIT License**. Issues, ideas, and pull requests are welcome as each phase rolls out.

---

## License

Released under the [MIT License](LICENSE).
