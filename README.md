# DoToday

**A focused, fully local task manager for macOS.** Organize projects, move work across a Kanban board, plan deadlines, and keep every attachment in your own vault.

DoToday is a native macOS app built with SwiftUI, SQLite, and GRDB. Your vault is a folder you choose, with its own database and attachments. The app works offline and needs no account or cloud service.

## Highlights

- Project overviews with category-level progress
- Kanban, list, and calendar views
- Custom workflow columns, project colors, and icons
- Task details, priorities, labels, due dates, recurring tasks, checklists, notes, and file attachments
- Drag and drop tasks and files
- Instant global search with **⌘K**, arrow-key navigation, and Enter to open a task
- Light, dark, and system appearance with customizable accent colors
- Local vaults with project, category, and task-based attachment folders
- English and Turkish interface

## Download

Download **DoToday-1.0.0-macos.dmg** from the [latest release](https://github.com/eaykutalp/DoToday/releases/latest). Open the disk image and drag DoToday into Applications.

DoToday is currently distributed as an ad hoc signed app and is not notarized. On first launch, macOS may require you to approve opening it in Privacy & Security.

**Requirements:** macOS 14 or later. The app works offline. Internet access is only needed to fetch Swift Package Manager dependencies when building from source.

## Quick start

1. Launch DoToday and choose **New Vault**. Select a folder where you want the vault stored.
2. Create a project, then add one or more categories.
3. Add tasks to a category. Use the board, list, or calendar view to plan the work.
4. Drop files onto a task card or its detail panel. DoToday stores a copy inside your vault.
5. Press **⌘K** to search tasks, categories, notes, and attachment names.

A vault contains a `DoToday.sqlite` database and an `Attachments` folder. Each vault is independent. To back one up, quit DoToday and copy the entire vault folder. The database is not encrypted.

## Features in detail

### Projects and categories

A project opens to an overview with category progress and upcoming deadlines. Projects can have custom colors and icons. Categories belong to a project and contain its tasks. Reorder projects and categories by dragging them in the sidebar.

### Tasks and workflows

Tasks include descriptions, priority, tags, due dates, recurring schedules, subtasks, notes, reminders, and attachments. Create and edit workflow columns to match your process. Changes in the task detail panel save automatically. Deleting a task or project permanently removes its attached vault files as well.

### Views and search

Switch between Kanban, list, and calendar views. Drag tasks between board columns or calendar dates. Press **⌘K** to open a focused search panel. Type to filter results, use **↑ / ↓** to navigate, **Return** to open the selected task, and **Esc** to close the panel. Search indexes task titles, descriptions, notes, checklist items, project and category names, and attachment names.

### Attachments and vaults

Drop files while creating a task or onto an existing task card or detail panel. DoToday stores managed copies under `Attachments/Project/Category/Task`. You can create multiple vaults, open an existing one, or reveal it in Finder. Keep the database and `Attachments` directory together when moving or backing up a vault.

### Appearance and language

Choose light, dark, or system appearance. Pick a preset accent, enter a hex color, or use the macOS color picker. The interface is available in English and Turkish.

## Keyboard shortcuts

| Shortcut | Action |
| --- | --- |
| ⌘N | New task |
| ⇧⌘N | New project |
| ⌥⌘N | New vault |
| ⌘O | Open vault |
| ⌘K | Open quick search |
| ⌘1 / ⌘2 / ⌘3 | Board / List / Calendar |
| ⌘Return | Toggle task completion |
| ⌘Delete | Delete selected task |

## Build from source

Requirements: Xcode command-line tools and Swift 6. From the repository root:

```sh
swift test
./Scripts/build-app.sh
open DoToday.app
```

GRDB is the only external runtime dependency. The build script creates a locally signed `.app` bundle. Distribution through a Developer ID signature and notarization is not configured yet.

## Project structure

- `Sources/VaultKit` contains the SQLite schema, models, and persistence layer.
- `Sources/DoToday` contains the SwiftUI app and workspace state.
- `Tests` contains persistence and application tests.

## License

No license has been selected yet. All rights reserved by the author unless a license is added. The generated soundtrack in the accompanying product video has a separate CC0 license; that does not apply to this application or repository.
