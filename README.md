# Placecard

Raid setups to the seat. For WoW Forever.

Paste a setup, press Apply, and Placecard sorts the raid to match it: every player in their group **and in their
seat** (their place in the group's list, top to bottom), one move at a time, each checked before the next.

```
1-Ben Forcer,Pariah Xlsx,Vai Pink,Warrior,Gideon Nav,2-Blayne Ashbringer,...,8-...
```

- **Setups**: `N-` starts group N, up to five names per group in seat order. A first name alone works when only one
  raider has it; two raiders with that first name is flagged, never guessed. A class name (`Warrior`) is a seat for
  any raider the setup doesn't name. `#Title` starts another setup, so one paste can hold a whole night.
- **Saved setups**: apply, edit, duplicate, export, rename, delete, or save the raid as it stands. Listed Z to A, so setups
  named by date run newest first. Apply also opens the setup in the Builder (it can be turned off).
- **Builder**: an 8x5 grid. Drag names in from the raid, your roster or your guild; drag seats around; then save or
  apply.
- **Roster**: import `KEY-Name` pairs (`PROTWARR1-Midori One`), see who's here, invited or offline, and invite the rest.
  Offline guild members are skipped (it can be turned off).
- **Report**: one line in chat when a sort ends (it can be turned off), plus anything it couldn't do and why. The
  Setups page has the full report.

Sorting needs raid lead or assist. Nobody is moved in combat: a sort pauses and goes on once everyone is out, or ends
there if you prefer (Options). The raid leader always sits first in their group (the server keeps them there).
Raiders a setup doesn't name stay where they are when there's room.
Every behaviour has a switch on the Options page.

`/placecard` or `/pc` opens the window; `/pc stop` stops a sort or invites.

## Install

Needs [**Xlibris**](https://github.com/Pariah/xlibris) (the look and window it shares with its sibling addons). Copy the `Xlibris` and `Placecard` folders into
`World of Warcraft/_forever_/Interface/AddOns/`, then restart the game.

## License

MIT, see [LICENSE](LICENSE).
