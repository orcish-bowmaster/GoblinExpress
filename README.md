<p align="center">
  <img src="docs/readme/brand/goblinexpress-banner.png" width="100%" alt="GoblinExpress, fast Open All, Gold Only looting, alt material routing, and COD safety for World of Warcraft Forever">
</p>

<p align="center">
  <b>A fast, safe, zero-bloat mailbox helper for World of Warcraft Forever.</b><br>
  Loot all your auction gold without filling your bags, send herbs and cloth to the right alt in one click, and never accidentally accept a sneaky COD.<br>
  Built natively for WoW Forever 1.60.1 with zero external libraries and zero popup taint.
</p>

<p align="center">
  <img src="docs/readme/brand/badge-client.svg" alt="client: WoW Forever 1.60.1 (16001)">
  <img src="docs/readme/brand/badge-version.svg" alt="version: v0.1.0">
  <img src="docs/readme/brand/badge-deps.svg" alt="dependencies: zero (pure Lua)">
  <br>
  <img src="docs/readme/brand/badge-feature1.svg" alt="inbox: Open All + Gold Only">
  <img src="docs/readme/brand/badge-feature2.svg" alt="routing: 7 smart alt categories">
  <img src="docs/readme/brand/badge-license.svg" alt="license: MIT">
</p>

<p align="center">
  <a href="https://github.com/orcish-bowmaster/GoblinExpress/releases/latest"><img src="docs/readme/brand/download.svg" alt="Download GoblinExpress v0.1.0"></a>
</p>

<p align="center">
  <a href="#what-it-does-in-plain-english">What it does</a> ·
  <a href="#smarter-inbox-looting">Inbox looting</a> ·
  <a href="#one-click-alt-routing">Alt routing</a> ·
  <a href="#cod-safety-and-mail-ledger">COD safety & ledger</a> ·
  <a href="#the-goblinworks-family">GoblinWorks family</a> ·
  <a href="#get-goblinexpress">Get it</a>
</p>

<br>

Think of **GoblinExpress** like a smart sorting desk attached right under your WoW mailbox. Instead of clicking 40 mails one by one or typing your alt's name every time you want to send crafting materials, GoblinExpress gives you clean buttons for **Open All**, **Gold Only**, your **Alts**, and **1-Click Material Fill** while keeping your bags and gold safe.

| | | |
|---|---|---|
| **Open All** loots your inbox from bottom to top, handles the 50/100 mail refresh cap, and skips COD mail | **Gold Only** grabs all your Auction House sale money without filling your bags with expired items | **Bag-Space Guard** stops before filling your last `N` normal bag slots (ignores quivers, soul, and herb bags) |
| **Alt Bar** automatically remembers every character you log into on your realm with class colors and profession roles | **7 Category Fill Buttons** (`Herbs`, `Ore`, `Cloth`, `Leather`, `Enchant`, `BoE`, `Recipes`) safely attach unbound mats in 1 click | **Mail Ledger & COD Safety** highlights COD rows in red, confirms big CODs safely, and logs your last 100 mails |

## What it does in plain English

Open any mailbox in Azeroth and you will see a sleek **GoblinExpress** strip tucked neatly below the `Inbox` / `Send Mail` tabs (or type **`/gexpress`** anytime for settings and your Mail Ledger):

- **On the Inbox tab:** You get **Open All**, **Gold Only**, **Stop**, and **Settings**.
- **On the Send Mail tab:** You get your **Alt Bar** (1-click recipient buttons) and 2 neat rows of **Category Fill** buttons (`Herbs`, `Ore`, `Cloth`, `Leather`, `Enchant`, `BoE`, `Recipes`).

## Smarter inbox looting

- **Reverse-Order Looting:** Walks from the bottom of your inbox upward so deleted empty mails never shift the list and skip items.
- **Handles 50+ Mails Automatically:** WoW only shows 50 mails at a time; when a page clears and more are waiting, GoblinExpress paces `CheckInbox()` cleanly so nothing gets left behind.
- **Smart Bag Guard:** Counts only real normal bag slots (`bagFamily == 0`) so a quiver or herb bag never tricks it into overflowing your backpack.
- **Skip Options:** Always skips COD mail during Open All, and lets you optionally skip Auction House or GM mail.

## One-click alt routing

1. Log onto your characters once so GoblinExpress remembers their names, class colors, and real realm name.
2. In **`/gexpress` -> Alts & Routing**, tag your alts by role (like *Herbalist*, *Tailor*, *Enchanter*, or *Bank Alt*) and assign which alt receives each category.
3. Next time you open **Send Mail**, click **`Herbs`** (or **`Cloth`**, **`BoE`**, etc.):
   - GoblinExpress fills the recipient (only if you have not already typed someone else!) and attaches up to 12 matching unbound items one by one.
   - **Never uses items:** Strictly uses `PickupContainerItem` + `ClickSendMailItemButton` (never `UseContainerItem`), so potions or lockboxes can never be accidentally opened or drunk.
   - **Never touches protected items:** Automatically skips soulbound gear, quest items, Hearthstones, and anything on your Protected List. You always click **Send** yourself.

## COD safety and mail ledger

- **Crimson COD Highlight:** Incoming COD mails stand out immediately in red, even when paging through your inbox.
- **Custom Confirm Prompt:** Big CODs prompt with a custom GoblinExpress dialog (never `StaticPopupDialogs`, so zero Blizzard UI taint).
- **Searchable Mail Ledger (`/gexpress ledger`):** Tracks your last 100 confirmed sent mails (`MAIL_SEND_SUCCESS`) and received Open All mails with gold and item counts.

## The GoblinWorks family

GoblinExpress is part of **GoblinWorks**, a suite of lightweight, zero-dependency addons built specifically for **WoW Forever (`1.60.1`)**:

<p align="center">
  <img src="docs/readme/brand/goblinworks-family.png" width="100%" alt="The GoblinWorks addon family for World of Warcraft Forever">
</p>

- [**GoblinFrame**](https://github.com/orcish-bowmaster/GoblinFrame) (`/gf`) - Graphics & FPS tuner with 5 tiers, 1-click FPS benchmarks, and safe rollback.
- [**GoblinStacks**](https://github.com/orcish-bowmaster/GoblinStacks) (`/gstacks`) - Consumable checklists, bags/bank tooltips, 1-click vendor restock, and native AH sync.
- [**GoblinExpress**](https://github.com/orcish-bowmaster/GoblinExpress) (`/gexpress`) - Smart mailbox Open All, Gold Only looting, alt routing, and COD protection.
- [**GoblinIntel**](https://github.com/orcish-bowmaster/GoblinIntel) (`/gintel`) - Live open-world combat bar, spell icon sequence, idle vs move gaps, and XP grind timer.
- [**GoblinProbe**](https://github.com/orcish-bowmaster/GoblinProbe) (`/gprobe`) - Per-addon CPU/hitch profiler, memory leak tracker, and anonymized Lua error reports.

## Get GoblinExpress

Built and tested for **World of Warcraft Forever `1.60.1` (`## Interface: 16001`)**.

1. Download **`GoblinExpress-v0.1.0.zip`** from the [Latest Release](https://github.com/orcish-bowmaster/GoblinExpress/releases/latest).
2. Extract the **`GoblinExpress`** folder into:
   ```text
   World of Warcraft\_forever_\Interface\AddOns\
   ```
3. Launch or restart WoW Forever and open any mailbox (or type **`/gexpress`**).

<details>
<summary><strong>Slash command reference</strong></summary>

| Command | Action |
|---|---|
| `/gexpress` or `/goblinexpress` | Toggle the GoblinExpress settings & ledger window |
| `/gexpress ledger` | Jump directly to the Mail Ledger tab |
| `/gexpress alts` | Jump directly to the Alts & Routing tab |
| `/gexpress reserve <0-20>` | Set how many free normal bag slots to keep reserved |
| `/gexpress protect <itemID>` | Add or remove an item from your Protected List |

</details>

## License

MIT. See [LICENSE](LICENSE).
