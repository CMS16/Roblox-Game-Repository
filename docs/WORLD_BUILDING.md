# World Building Guide: Creating Hand-Built Chapter Maps

Welcome to the world-building pipeline! This guide walks you step-by-step through creating, testing, and saving hand-built chapter environments for the game without writing any code.

---

## 1. Quick Start: Using the Placeholder as a Template

The engine generates a valid placeholder map that already contains all required markers, zones, and spawn points with the exact names the game expects. Starting from this template guarantees you never miss a required marker.

### Step-by-Step:
1. **Press Play** in Roblox Studio.
2. In the **Explorer** window, click the **Current: Client / Server** toggle button in the top ribbon (or press `F8`) to switch to the **Server** view.
3. Locate `Workspace.ChapterMap`.
4. Right-click `ChapterMap` and select **Copy** (`Ctrl + C` or `Cmd + C`).
5. **Stop** the game session (`Shift + F5`).
6. In Explorer, navigate to `ServerStorage > ChapterMaps`.
7. Right-click `ChapterMaps` and select **Paste Into** (`Ctrl + Shift + V`).
8. Rename the pasted model to match your chapter's map name:
   - For Chapter 2, rename it to `Chapter_2`.
   - By default, the game looks for `Chapter_<id>`.
9. Now you can move parts, build walls, place custom models, adjust lights, and decorate your scene!

> [!NOTE]
> When you press Play now, the game will automatically detect `ServerStorage.ChapterMaps.Chapter_2` and load your custom map instead of the placeholder.

---

## 2. Chapter 2 Marker Reference Table

A **marker** is any part or model that the game code looks up by name to control spawning, checkpoints, objectives, and chapter transitions. 

You can build your map freely around these markers, reposition them anywhere, or replace simple parts with detailed models.

| Marker Name | Role & In-Game Purpose | Allowed Instance Types | Runtime Normalization (Automatic) |
|---|---|---|---|
| `SpawnLocation` | **Initial Spawn & Checkpoint 1**<br>Where the player spawns when entering the chapter. | `SpawnLocation`, `BasePart`, or `Model` | Anchored automatically. |
| `Objective_GoTo_Part` | **Objective 1 Target (Reach Area)**<br>When the player walks into this zone, Objective 1 completes and advances to Objective 2. | `BasePart` or `Model`<br>*(Every axis must be $\ge$ 1 stud)* | Anchored = `true`, CanCollide = `false`, CanTouch = `true`, Transparency = `1`. Any helper BillboardGuis are hidden. |
| `Checkpoint_Terminal_Part` | **Checkpoint 2 (Terminal Area)**<br>If the player dies while interacting with the terminal, they respawn here. | `BasePart` or `Model` | Anchored = `true`, CanCollide = `false`, Transparency = `1`. |
| `Objective_Interact_Part` | **Objective 2 Target (Terminal)**<br>The object the player interacts with to start dialogue and make choices. | `BasePart` or `Model` (with a `PrimaryPart` or `BasePart`) | Automatically ensures an `ObjectivePrompt` (`ProximityPrompt`) is attached. Starts disabled; enabled when Objective 2 begins. |
| `Objective_End_Part` | **Objective 3 End Trigger (Extraction)**<br>When the player walks into this volume, Chapter 2 completes and displays the chapter end screen. | `BasePart` or `Model`<br>*(Every axis must be $\ge$ 1 stud)* | Anchored = `true`, CanCollide = `false`, CanTouch = `true`, Transparency = `1`. Any helper BillboardGuis are hidden. |

### Model Markers
You do **not** have to use plain grey blocks for interact targets! For example:
- You can place a detailed sci-fi terminal or desk `Model` in your map.
- Rename the model to `Objective_Interact_Part` (or set its `PrimaryPart`).
- The game will automatically detect it, attach the interaction prompt, and calculate prompt distances from its primary part.

### Zone Visibility
Keep your GoTo and End trigger parts visible and brightly colored while editing so you can easily see and align your trigger boundaries! When the game runs, the engine automatically makes them completely invisible (`Transparency = 1`) and non-collidable (`CanCollide = false`).

---

## 3. Saving Your Work via Rojo and Git

Rojo synchronizes files between your filesystem and Roblox Studio. However, **changes you make inside Studio Explorer are in Studio memory only until explicitly exported to disk.**

### How to Save Your Map:
1. In Studio Explorer, locate your map model under `ServerStorage.ChapterMaps.<mapName>` (e.g., `Chapter_2`).
2. Right-click the model and click **Save to File...**.
3. Save the file as a Roblox Model file (`.rbxm`):
   - Path: `src/server/ChapterMaps/Chapter_2.rbxm`
4. In your terminal or Git GUI, commit your saved `.rbxm` file:
   ```bash
   git add src/server/ChapterMaps/Chapter_2.rbxm
   git commit -m "feat(maps): hand-crafted environment for Chapter 2"
   ```

> [!WARNING]
> **Edits made in Studio are NOT automatically saved to disk.**
> If you close Studio or pull changes from Git without saving the model to `src/server/ChapterMaps/<mapName>.rbxm`, your studio changes will be lost. Always re-save to file after editing!

---

## 4. Terrain Warning: Do Not Use `Workspace.Terrain`

> [!IMPORTANT]
> `Workspace.Terrain` (Roblox voxel terrain) is **global to the entire game**.
> - Terrain is **not** contained within your map model.
> - Terrain is **not** saved when you export `Chapter_2.rbxm`.
> - Any voxel terrain sculpted in Workspace will persist everywhere—including the main menu and other chapters!

### Ground Construction:
- Build all ground, roads, floors, and platforms using `Part`, `MeshPart`, or modular asset kits inside your `ChapterMap` model.
- If you want to use voxel terrain in the future, let the engineering team know so a terrain serialization/loading system can be built.

---

## 5. Basic World-Building Rules & Guidelines

To ensure smooth gameplay, great visuals, and high performance across all devices (PC, console, and mobile):

1. **Character Scale:**
   - Standard Roblox characters are approximately **5 studs tall** and **2 to 3 studs wide**.
   - Standard doorways should be at least **7–8 studs tall** and **4–5 studs wide** so players do not snag their cameras or shoulders.
2. **Anchor Static Geometry:**
   - **Always anchor your walls, floors, ceilings, and decor (`Anchored = true`)!**
   - Unanchored parts will fall, slide, or drift under the physics engine, wasting server CPU. The map validator will warn you if any unanchored parts are found.
3. **Avoid Free-Model Scripts:**
   - Never insert models from the Roblox Toolbox that contain unknown scripts, `ModuleScripts`, or `LocalScripts`.
   - Free models can contain hidden backdoors, malicious require scripts, or lag-inducing code. Only use raw models, meshes, textures, and sounds.
4. **Part Budget (Mobile Optimization):**
   - Keep the total part count for a chapter map under **5,000 BaseParts**.
   - The map validator will issue a warning if your map exceeds 5,000 parts.
   - Use `MeshParts` with modular kits rather than thousands of tiny individual brick parts.
5. **Avoid Heavy CSG Unions:**
   - Avoid creating complex in-Studio CSG Unions (`UnionOperation`) with hundreds of operations, as they can cause collision glitches, invisible walls, and slow load times. Prefer imported `.fbx` / `.obj` meshes.
6. **Floor Coverage:**
   - Ensure the playable area has a solid, collidable floor part (named with `Floor`, `Ground`, `Platform`, or a large horizontal surface).

---

## 6. Validating Your Map with `/validatemap`

The game includes a built-in Studio validator command to verify that your map has all required markers and meets performance standards before you test or commit.

### How to Run:
1. In Studio, press **Play** (or Start Local Server).
2. Open the chat window.
3. Type:
   ```text
   /validatemap
   ```
   *(or `/validatemap 2` to validate Chapter 2 specifically)*
4. Check the **Output** window.

### Interpreting the Output:
- **PASS:**
  ```text
  [MapManager] /validatemap running for Chapter 2 ('Chapter_2')...
  [MapManager] Validation report for 'Chapter_2' (Chapter 2):
    PASS: 0 errors, 0 warning(s).
  ```
  Your map is ready for playtesting and git commit!

- **FAIL (Errors):**
  ```text
  [MapManager] Validation report for 'Chapter_2' (Chapter 2):
    FAIL: 1 error(s), 0 warning(s):
      [ERROR] Required marker 'Objective_End_Part' is missing from map 'Chapter_2' (required by: objective Obj_3_EndTrigger (EndTrigger)).
  ```
  *Errors prevent the chapter from launching.* The game will cleanly abort back to the menu with an error message instead of crashing. Check the marker name spelling and hierarchy.

- **Warnings (Non-blocking):**
  ```text
  [MapManager] Validation report for 'Chapter_2' (Chapter 2):
    PASS: 0 errors, 1 warning(s).
      [WARNING] 3 unanchored BasePart(s) found outside markers (they will fall or drift under physics). First 3: Workspace.ChapterMap.Crate; Workspace.ChapterMap.Barrel; Workspace.ChapterMap.LightFixture
  ```
  *Warnings do not prevent launch*, but point out performance or physics issues you should fix before shipping.
