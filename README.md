# Doombo

Doombo is a KoLmafia script for the Crimbo 2026 Endless Hell Labyrinth. It
downloads the labyrinth map, then reports and farms from that
saved map: bold-room combat burns, gem veins and Meat mounds, elemental gem
piles, Crimbonium pickaxe mining, and the daily gem bonanza.

Every command that spends Meat or adventures journals the attempt first,
checks the live prompt before submitting, verifies the exact inventory and
adventure change afterwards, and stops on anything it cannot confirm. It never
donates Helletite.

## Install

```text
git checkout https://github.com/UtoTurtMcGurt/Doombo.git main
```

Then run `doombo map` in the gCLI to download the labyrinth. Run it again when
new areas open. The **Doombo** relay script can still import the map as a backup.

## Automatic farming

`doombo auto preview 100` shows the plan. `doombo auto 100` runs it and keeps 100
adventures. See `docs/commands.md`.

## First commands

These only read local state or inspect the game; none of them spend anything.

```text
doombo help
doombo plan
doombo update
doombo mine
doombo gems
```

See [docs/commands.md](docs/commands.md) for the full command guide, spending
rules and examples.

## Files

| Path | Purpose |
|---|---|
| `scripts/doombo.ash` | The gCLI script |
| `relay/relay_Doombo.ash` | Backup relay page that imports the labyrinth map |
| `data/doombo-map.js` | Browser-side map reader used by the relay page |
| `tests/` | Offline test suite (no game connection, no spending) |

Doombo writes its per-character state to `data/doombo26_<name>_*.txt`.

## Testing

From PowerShell, point the suite at any recent KoLmafia jar:

```powershell
tests/test-doombo.ps1 -Jar path/to/KoLmafia.jar
```

It runs every command against a mocked game in a temporary folder and prints
`PASS` per scenario.

## License

MIT. See [LICENSE](LICENSE).
