# Open Project Decisions

This document tracks decisions that need to be made before the corresponding implementation phases.

| # | Decision Item | Relevant Phase | Status | Details / Options |
|---|---|---|---|---|
| **1** | **Main Menu Layout & Accent** | Phase 2 | **Implemented (Design A)** | Design A (left-hand stacked buttons) implemented with Warm Amber `#E5A83B` accent. Theme table in `Shared/Constants.luau`. |
| **2** | **Game Title & Tagline** | Phase 2 | **Placeholders active** | Placeholder `"[GAME TITLE]"` and `"[TAGLINE: ONE SHORT LINE, NO SPOILERS]"` stored in `Shared/Constants.luau`. |
| **3** | **Featured SCP Entities** | Phase 7 / 8 | **Pending** | Selection of the primary antagonist SCP (less-overused entity) alongside supporting entities across rural settings (e.g., SCP-323, SCP-352, SCP-2427-3, SCP-023, SCP-2845). |
| **4** | **Total Chapter Count** | Phase 3 / 8 | **Pending** | Currently drafted for 6 chapters in `ChapterData.luau`. Can be adjusted up or down based on scope. |
| **5** | **Combat & Survival Style** | Phase 7 | **Pending** | Stealth focus (hiding, distractions, stamina) vs. tactical firearms vs. mixed survival horror. |
| **6** | **Branching Decisions & Impact** | Phase 4 / 5 | **Pending** | Which player dialogue/action choices change gameplay paths, survivor fates, or the ending sequence. |
| **7** | **Multiplayer Architecture** | Phase 4 / 5 | **Resolved: Solo only, no co-op** | Strictly single-player story game. Never design for co-op. All architecture (spawning, objectives, dialogue, checkpoints, and save progression) assumes a single player. |
| **8** | **Thumbnail Creation Pipeline** | Phase 3 / 8 | **Pending** | In-game screenshot renders with post-processing vignette vs. external custom illustrations. |

