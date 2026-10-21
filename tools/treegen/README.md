# Procedural Tree Mesh Generator & Import Workflow

This tool generates deterministic, textured conifer and deciduous tree meshes for Chapter 2, replacing low-poly primitive wedges with layered drooping branches, ragged conifer silhouettes, and high-detail bark and needle textures.

---

## 1. How to Run `make_trees.py`

### Prerequisites
Requires Python 3.10+ and the following packages:
```bash
pip install pillow matplotlib
```

### Execution
From the project root:
```bash
python tools/treegen/make_trees.py
```

### Output Files (`tools/treegen/out/`)
* **16 Wavefront `.obj` files:**
  - `SpruceTall_1.obj`, `SpruceTall_2.obj`, `SpruceTall_3.obj` (~80 studs, ~3,180–3,420 triangles)
  - `SpruceMid_1.obj`, `SpruceMid_2.obj` (~52 studs, ~2,172 triangles)
  - `SpruceSmall_1.obj`, `SpruceSmall_2.obj` (~35 studs, ~1,596 triangles)
  - `Pine_1.obj`, `Pine_2.obj` (~85 studs, ~2,280 triangles)
  - `Birch_1.obj`, `Birch_2.obj` (~44 studs, ~1,816 triangles)
  - `DeadSnag_1.obj`, `DeadSnag_2.obj` (~44 studs, ~168 triangles)
  - `FarSpruce_1.obj`, `FarSpruce_2.obj`, `FarSpruce_3.obj` (~45 studs, ~330 triangles)
* **`tree_atlas.png`:** Unified 1024x1024 RGB texture atlas containing dark needle foliage, spruce/pine bark, birch bark, and weathered dead wood. No alpha channel.
* **`preview.png`:** 2-angle flat-shaded renders of all 7 species with triangle counts and dimensions.

### Technical Budgets
* **Tier A Species:** Max 4,000 triangles per model (all generated models are 168–3,420 triangles).
* **Tier B Species (`FarSpruce`):** Max 500 triangles per model (generated models are 330 triangles).

---

## 2. Studio Import Workflow

Because external scripts cannot upload assets directly into Roblox Studio, follow these manual import steps in Roblox Studio:

### Step 1: Import 3D Meshes
1. Open the project place file in **Roblox Studio**.
2. Open the **Asset Manager** window (**View** -> **Asset Manager**).
3. Under **Meshes**, click the **Bulk Import** button (or use **Model** -> **3D Importer**).
4. Select all 16 `.obj` files from `tools/treegen/out/`.
5. In the 3D Importer settings:
   - **File Unit:** Set to **Studs** (1 unit = 1 stud).
   - **Invert Negative Scale:** Unchecked.
   - **Import as MeshPart:** Checked.
6. Click **Import**.

### Step 2: Upload Texture Atlas
1. In **Asset Manager** -> **Images**, click **Bulk Import** and upload `tools/treegen/out/tree_atlas.png`.
2. Once uploaded, right-click the asset and select **Copy Asset ID** (e.g. `rbxassetid://1234567890`).

### Step 3: Populate and Configure `ServerStorage.TreeAssets` (Automated)
Instead of manually moving and configuring 16 parts by hand, use the automated **`TreeImport`** tool from the Studio Command Bar:

1. **Check imported meshes in Workspace:**
   ```luau
   require(game.ServerScriptService.tools.TreeImport).Check()
   ```
   *Expected output: Lists all 16 imports found in Workspace, verifies their types and heights, and warns if any are missing or duplicated.*

2. **Organize, configure properties, set trunk base pivots, and move to `ServerStorage.TreeAssets`:**
   ```luau
   require(game.ServerScriptService.tools.TreeImport).Organise("rbxassetid://YOUR_TEXTURE_ID_HERE")
   ```
   *Automatically sets `Anchored = true`, `CanCollide = false`, `CanQuery = false`, `CanTouch = false`, `CastShadow`, `PivotOffset` at base $(0, -Size.Y/2, 0)$, moves them into `ServerStorage.TreeAssets`, deletes the originals from Workspace, and registers an undo checkpoint with ChangeHistoryService.*

### Step 4: Validate with `AssetLibrary.ReportAssets()`
In the Studio Command Bar, run:
```luau
require(game.ServerScriptService.tools.AssetLibrary).ReportAssets()
```
Expected output: A verification report confirming all 7 species are recognized with their variants, base pivots, dimensions, and materials.

---

## 3. Tree Import Command Summary

| Command | Purpose |
| :--- | :--- |
| `require(game.ServerScriptService.tools.TreeImport).Check()` | Inspects Workspace imports without moving anything |
| `require(game.ServerScriptService.tools.TreeImport).Organise("rbxassetid://...")` | Auto-configures, pivots, textures, and moves to `ServerStorage.TreeAssets` |
| `require(game.ServerScriptService.tools.AssetLibrary).ReportAssets()` | Audits `ServerStorage.TreeAssets` and reports status |
| `require(game.ServerScriptService.tools.AssetLibrary).Preview()` | Spawns a row of all imported variants 60 studs ahead of the camera |
| `require(game.ServerScriptService.tools.AssetLibrary).ClearPreview()` | Removes the preview folder |

---

## 4. Fallback Mechanism
If `game.ServerStorage.TreeAssets` is empty or missing, `AssetLibrary.Get(name)` automatically falls back to the native procedural wedge models. Zero breakage occurs if meshes are not yet imported.

