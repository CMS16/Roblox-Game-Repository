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

### Step 3: Populate `ServerStorage.TreeAssets`
1. In the Studio Explorer, look under `game.ServerStorage`.
2. Create a `Folder` named **`TreeAssets`** if it does not already exist:
   ```luau
   -- Run in Command Bar if needed:
   local f = Instance.new("Folder")
   f.Name = "TreeAssets"
   f.Parent = game.ServerStorage
   ```
3. Drag or paste the 16 imported `MeshPart`s into `game.ServerStorage.TreeAssets`.
4. Verify that each `MeshPart` has its exact variant name:
   - `SpruceTall_1`, `SpruceTall_2`, `SpruceTall_3`
   - `SpruceMid_1`, `SpruceMid_2`
   - `SpruceSmall_1`, `SpruceSmall_2`
   - `Pine_1`, `Pine_2`
   - `Birch_1`, `Birch_2`
   - `DeadSnag_1`, `DeadSnag_2`
   - `FarSpruce_1`, `FarSpruce_2`, `FarSpruce_3`

### Step 4: Configure MeshPart Properties
Select all 16 `MeshPart`s in `ServerStorage.TreeAssets` and set:
- **Anchored:** `true`
- **CanCollide:** `false`
- **CanQuery:** `false`
- **CanTouch:** `false`
- **TextureID:** Set to the uploaded texture ID (or configure `AssetLibrary.Config.TreeTextureId = "rbxassetid://..."`).
- **CastShadow:** `true` for Tier A species; `false` for `FarSpruce_1..3`.

### Step 5: Verify Pivot Placement
1. Select any mesh in `ServerStorage.TreeAssets` and switch to the **Move** tool (`Ctrl + 2`).
2. Verify that the move pivot gizmo sits directly at the center of the trunk base at $(0, 0, 0)$ (where the trunk enters the ground).
3. If Studio centered the bounding box instead of preserving the base origin, run this one-liner in the Studio Command Bar to reset base pivots:
   ```luau
   for _, m in ipairs(game.ServerStorage.TreeAssets:GetChildren()) do
       if m:IsA("MeshPart") then
           m.PivotOffset = CFrame.new(0, -m.Size.Y * 0.5, 0)
       end
   end
   ```

### Step 6: Validate with `AssetLibrary.ReportAssets()`
In the Studio Command Bar, run:
```luau
require(game.ServerScriptService.tools.AssetLibrary).ReportAssets()
```
Expected output: A verification report confirming all 7 species are recognized with their variants, pivots, dimensions, and materials.

---

## 3. Fallback Mechanism
If `game.ServerStorage.TreeAssets` is empty or missing, `AssetLibrary.Get(name)` automatically falls back to the native procedural wedge models. Zero breakage occurs if meshes are not yet imported.
