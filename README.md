# GoblinExpress

**Part of the GoblinWorks suite for WoW Forever (1.60.1).**

Fast, zero-dependency mailbox **Open All**, **Gold Only**, smart alt material routing, COD safety, and mail ledger for **WoW Forever (`1.60.1` / `Interface: 16001`)**.

## Features

- **Reverse-Order Open All & Gold Only**: Walks the inbox from `GetInboxNumItems()` down to `1`, re-reading headers after every `MAIL_INBOX_UPDATE`, with throttled `CheckInbox()` handling for the 50-shown / 100-total inbox cap.
- **Regular Bag-Space Guard**: Counts only standard bag free slots (`bagFamily == 0`) so specialty bags never cause inventory-full stalls.
- **Smart Alt Bar & Safe Category Fill**: Tracks same-realm, same-faction alts (`Name-Realm`) and attaches unbound Herbs, Ore, Cloth, Leather, Enchanting mats, BoE Greens, and Recipes one item per `MAIL_SEND_INFO_UPDATE` via `C_Container.PickupContainerItem` + `ClickSendMailItemButton` (never `UseContainerItem`). You still review and click Send.
- **COD Safety & Mail Ledger**: Highlights COD mail rows in crimson, displays a custom non-tainting confirmation warning above your threshold, and records the last 100 sent/received mails per character.

## Commands

- `/gexpress` - Toggle settings, alt routing, and mail ledger window
- `/gexpress ledger` - Open the Mail Ledger tab
- `/gexpress alts` - Open the Alts & Routing tab
- `/gexpress reserve <0-20>` - Set regular bag free-slot reserve
- `/gexpress protect <itemID>` - Toggle an itemID on the Protected List

## Installation

Copy the `GoblinExpress` subfolder into `World of Warcraft/_forever_/Interface/AddOns/GoblinExpress/`.

## License

MIT License (c) 2026 orcish-bowmaster.
