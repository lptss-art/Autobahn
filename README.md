# Autobahn

Jeu 2D de gestion et de conception d'échangeurs autoroutiers dans le style de *Freeways*, développé avec **Godot Engine 4.6** (moteur de rendu **GL Compatibility**).

## Structure du projet

- `scenes/` : Scènes Godot (`.tscn`), dont `scenes/main.tscn` comme scène principale.
- `scripts/` : Scripts GDScript (`.gd`).
- `assets/` : Ressources graphiques, audio et polices.
- `addons/` : Extensions locales (les addons GoPeak MCP ne sont pas versionnés dans Git).

## Configuration locale (GoPeak MCP)

Les 3 addons GoPeak (`auto_reload`, `godot_mcp_editor`, `godot_mcp_runtime`) sont ignorés par `.gitignore` et doivent être installés localement dans `addons/` puis activés dans Godot :
**Projet → Paramètres du projet → Extensions (Plugins)**.
