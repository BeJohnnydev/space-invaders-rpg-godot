# SpaceInvadersRPG — AI Agent Rules

Concise rules and project context for AI agents working on **SpaceInvadersRPG**.

## 1. Engine & Conventions

- **Engine:** Godot **4.8** (`Mobile` renderer, `config/features = ["4.8", "Mobile"]`).
- **Language:** GDScript with **strict static typing** (explicit types on variables, parameters, return values, signals, and typed arrays/collections).
- **English Only:** **ALL** filenames, folders, scene names, node names, groups, variables, functions, signals, comments, commit messages, and documentation must be in **English**.
  - Note: A few legacy comments in existing scripts are in Spanish; keep all new/edited code and comments strictly in English.

## 2. Target Platform

- **Platform:** **Android** portrait mobile game (`1080x1920` viewport, `canvas_items` / `expand` stretch, portrait orientation, touch input with mouse-to-touch emulation enabled for desktop testing).
- **Case-Sensitive Paths Are Mandatory:** Android APKs/PCKs use a case-sensitive filesystem, unlike Windows. Every `res://` path in `load()`, `preload()`, `.tscn` references, and exports must match the exact on-disk casing (e.g., `res://scenes/gameplay/Bullet.tscn`, `res://scenes/gameplay/Enemy.tscn`).

## 3. Current Architecture

Main scene: `res://scenes/main/Main.tscn`

### Scenes (`scenes/`)
- `res://scenes/main/Main.tscn` — Root `Node2D` (`Main`) instancing `Player` and `WaveManager`.
- `res://scenes/gameplay/Player.tscn` — `Area2D` (`Player`) with `ColorRect`, `CollisionShape2D`, and `Muzzle` (`Marker2D`).
- `res://scenes/gameplay/Enemy.tscn` — `Area2D` (`Enemy`, group `"enemies"`) with `ColorRect` and `CollisionShape2D`.
- `res://scenes/gameplay/Bullet.tscn` — `Area2D` (`Bullet`) with `ColorRect`, `CollisionShape2D`, and `VisibleOnScreenNotifier2D`; uses `res://scripts/entities/Bullet.gd`.

### Scripts (`scenes/` & `scripts/`)
- `res://scenes/main/WaveManager.gd` — Attached to `WaveManager`; spawns grid waves of `Enemy.tscn`, handles horizontal movement, edge drops, wave speed scaling, lose-line scene reload, and `Enemy.died` handling.
- `res://scenes/gameplay/Player.gd` — Attached to `Player`; handles horizontal touch/drag movement clamped to viewport bounds and auto-fires `bullet_scene` via `ShootTimer` (with a runtime fallback timer if missing).
- `res://scenes/gameplay/Enemy.gd` — Attached to `Enemy`; manages `hp`/`max_hp` and `xp_value`, implements `take_damage(amount)` with hit flash, emits `died(xp_value: int, enemy_position: Vector2)`, and frees itself at `<= 0` HP.
- `res://scripts/entities/Bullet.gd` — Attached to `Bullet`; moves upward, damages `"enemies"` areas via `take_damage(damage)` on `area_entered`, and frees itself on impact or `screen_exited`.

## 4. Guardrails for AI Agents

- **Do NOT modify `.tscn` files or `export_presets.cfg`** unless explicitly requested by the user.
- **Keep `.gd` scripts modular:** Prefer small, single-responsibility scripts communicating through explicit typed signals rather than tight node-tree coupling.
- **Use safe null/validity checks:** Prefer `get_node_or_null(...)`, `@export` references, `is_instance_valid(...)`, and graceful warnings (`push_warning(...)`) instead of unchecked `$NodePath` lookups that crash if a scene node is missing or renamed.
- **Node & Signal Checklist Required:** Whenever creating or modifying a script that expects specific scene nodes, groups, `@export` properties, or signal connections, always include a concise **Scene Setup Checklist** in your response listing:
  - Required child/scene nodes (exact names & types)
  - Required groups and `@export` assignments
  - Required signals (built-in or custom) and where they should be connected
