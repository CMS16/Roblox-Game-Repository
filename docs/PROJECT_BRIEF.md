# SCP Story Game: Project Brief & Architecture Reference

## 1. High-Level Summary
- **Platform:** Roblox
- **Language:** Luau (`--!strict` typing preferred)
- **Tooling:** Rojo 7.7.1, VS Code / Antigravity IDE
- **Setting:** Rural, rustic terrain — deep forests, an isolated village, abandoned lumber mills, rustic outskirts.
  * *Critical rule:* The game is **NOT** set inside a sterile SCP containment compound or prison facility.
- **Narrative Framing:** 
  - Chapter 1 represents the dramatic climax/ending of the story.
  - Successive chapters act as chronological prequels tracking a former D-Class operative working towards freedom and induction into an NTF (Nine-Tailed Fox) program.
  - The story escalates from localized anomaly inspections into a global-scale crisis.

## 2. Key Mechanics & Systems
1. **Dynamic Menu & Chapter Select:**
   - Cinematic camera drifting smoothly across a rustic map backdrop.
   - Start, Options, Credits, Exit interface.
   - Horizontal side-scrolling chapter carousel driven by `ChapterData.luau`.
   - Locked chapters rendered greyed-out with a `?` icon and redacted information.
2. **Persistent Progression & Choice Flags:**
   - `SaveService` wrapping `DataStoreService` with `pcall` retry logic and session caching.
   - Player choices recorded as persistent flags that alter dialogue branches and mission outcomes.
3. **Modular Chapter Framework:**
   - Reusable chapter lifecycle (Map load/unload, checkpoint spawning, dynamic objectives, end-of-chapter unlock dispatch).
4. **Custom SCP Encounters:**
   - Intelligent pathfinding entities leveraging `PathfindingService`.
   - Distinct encounters per chapter including lesser-known / fresh SCP entities.

## 3. Engineering & Style Rules
- **Modular Design:** One `ModuleScript` per system. No monolithic scripts.
- **Strict Typing:** Annotate files with `--!strict` where practical.
- **Phase Isolation:** Complete and verify one phase at a time before proceeding.
- **Licensing Compliance:** SCP Foundation content is licensed under **CC BY-SA 3.0**. Author attributions and license notes must be prominently displayed in the in-game Credits screen.
