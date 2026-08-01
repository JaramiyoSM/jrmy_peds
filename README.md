# jrmy_peds

Persistent ped management for FiveM servers running Qbox, QBCore or ESX.

Administrators can assign GTA V or custom peds to online players. Every assignment is stored in MySQL, and players can open their personal collection to switch between the peds they own.

Developed by **Jaramiyo**.

## Features

- Personal ped collection for each character or license.
- Administrative panel for creating, editing and removing assignments.
- GTA V and streamed custom ped support.
- Client-side model validation before an assignment is saved.
- Persistent selections, revocations and activity history.
- Safe restoration of the player's original appearance.
- Optional automatic ped application after character load.
- Spanish and English interface.
- Server-side permission, identity and ownership validation.
- Appearance support for Illenium Appearance, FiveM Appearance, QB Clothing and ESX Skin.

## Requirements

- [oxmysql](https://github.com/overextended/oxmysql)
- Qbox, QBCore or ESX
- Any custom ped resources you plan to assign

An appearance resource is recommended. If none is available, `jrmy_peds` uses its native appearance backup.

## Installation

1. Copy `jrmy_peds` into your server resources folder.
2. Start it after `oxmysql`, your framework, your appearance resource and any custom ped resources.

```cfg
ensure oxmysql
ensure qbx_core
ensure illenium-appearance
ensure your-custom-peds
ensure jrmy_peds
```

Replace `qbx_core` and the appearance resource with the ones used by your server.

3. Grant administrative access in `server.cfg`:

```cfg
add_ace group.admin jrmy_peds.admin allow
```

4. Restart the server.

The required database tables are created automatically. You can also import `sql/install.sql` manually.

## Commands

| Command | Description |
| --- | --- |
| `/peds` | Opens the player's ped collection. |
| `/pedadmin` | Opens the administrative panel. |
| `/pedoff` | Restores the player's original appearance. |

Command names can be changed in `config.lua`.

## Assigning a ped

1. Open `/pedadmin`.
2. Select an online player.
3. Enter a display name and the exact ped model.
4. Choose GTA V or Custom.
5. Add an optional image and note.
6. Confirm the assignment.

The target client validates the model before it is written to the database. Custom ped resources must be running and available to every player who needs to use them.

## Player collection

Players with assigned peds can use `/peds` to view their collection, search by name or model and equip any available ped.

The selected ped is saved in MySQL. When `Config.AutoApplyOnJoin` is enabled, it is applied again after the character loads. `/pedoff` restores the original character while keeping the assigned collection available.

## Configuration

The main options are available in `config.lua`:

| Option | Description |
| --- | --- |
| `Config.Framework` | `auto`, `qbox`, `qb` or `esx`. |
| `Config.Locale` | `es` or `en`. |
| `Config.IdentityScope` | Stores assignments by `character` or `license`. |
| `Config.Appearance` | Selects or automatically detects the appearance integration. |
| `Config.AutoApplyOnJoin` | Applies the saved ped after character load. |
| `Config.AutoApplyDelay` | Delay before automatic application. |
| `Config.MaxPedsPerPlayer` | Maximum active assignments per owner. |
| `Config.ChangeCooldown` | Cooldown between ped changes. |
| `Config.BlockInVehicle` | Prevents changes inside vehicles. |
| `Config.BlockWhenDead` | Prevents changes while dead. |
| `Config.CloseOnApply` | Closes the panel after applying or restoring. |

Choose `Config.IdentityScope` before using the resource on a production server. Changing it later will make existing assignments belong to a different identity scope.

## Administrative access

Access is accepted through `Config.AdminAce` or any framework group enabled in `Config.AdminGroups`.

All administrative actions are validated on the server. Player targets use temporary sessions, and assignment ownership is checked again before every database change.

## Appearance restoration

`Config.Appearance = 'auto'` checks the supported appearance resources and falls back to native restoration when needed.

The original appearance is stored separately for each server and character. This allows the resource to recover safely after a restart without mixing character data.

## Client exports

```lua
exports.jrmy_peds:OpenMenu()
exports.jrmy_peds:OpenAdmin()
exports.jrmy_peds:Restore()

local grantId, model = exports.jrmy_peds:GetActivePed()
```

## Database tables

- `jrmy_peds_grants`: active assignments and revocation history.
- `jrmy_peds_profiles`: saved ped selection for each owner.
- `jrmy_peds_audit`: administrative and player activity history.

## License

MIT © 2026 Jaramiyo
