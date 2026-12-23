# Doombo mining and gems

Run `doombo help` for syntax. Install and testing notes are in the [README](../README.md).

## Automatic farming

| Command | What it does |
|---|---|
| `doombo auto preview [RESERVE]` | Show stock, targets and the planned split of adventures. Spends, equips and casts nothing. |
| `doombo auto RESERVE [max N] [nocombat] [nopicks]` | Run the plan. Stops at RESERVE, or after N adventures. |
| `doombo auto minpile [GEMS]` | Show or set the smallest pile taken before diamond veins. The default is 20 gems. 0 takes every pile first. |
| `doombo auto veins [GEM]` | Show or set the vein gem: `default` (diamonds, the default), `hot`, `cold`, `stench`, `spooky`, `sleaze`, or `goals`. A gem gets every vein adventure until the reserve or until the map has no more of its veins. Piles follow the same switch: outside `goals` they take every element's reachable piles, with no gem targets. `goals` mines diamonds, then elements, and takes piles, only up to each gem target. |

Order: update the map, pickaxes, diamond bonanza, piles of every element (under `goals`: piles until every element reaches its first step, then its second step), veins of the vein gem (diamonds unless `auto veins` says otherwise; with `goals`, only up to the diamond target), piles under the minimum size, veins for elements still short, then fights in the farthest diamond room. One adventure is held for the bonanza until the end; if no diamond vein offers one, it takes the gem with the largest gap.

The first step is 1,100 of each gem: 100 for the off-hand and 1,000 for the Grimoire. Owning either one, or having used the Grimoire, removes its price. The second step adds 10,000. Diamonds go straight to the second step. These targets replace `doombo goal` for `auto` only.

Pile runs use owned resistance skills and potions. Veins use an owned 7-Foot Dwarven mattock, Mer-kin digpick or Dwarvish War Mattock. Running out of a source is a normal end. An unverified pickup, or an unsafe character state, stops the command.

### Pile list and minimum size

`auto` and `auto preview` download the public pile list at https://crimbo26.lib.co.nz/piles.json, published by libraryaddict, once per run. The request carries no cookies, player name or account data.

- **A hint, not an authority:** bad rows are ignored, only piles on your saved map count, and requirements you measured yourself win. Every pickup still checks the live prompt first. If a pile needs more than the list says, `auto` saves the real requirement and moves on.
- **Unlisted piles** are still found by scanning at low resistance. If the download fails, every pile is found that way.
- **Minimum size:** a diamond vein gives about 4.5 gems an adventure, worth roughly 14 to 22 elemental gems at December 2026 prices. Piles under `minpile` therefore wait until after diamond veins. They still come before elemental veins.
- **Shortfall:** the preview shows how many gems the reachable piles hold for each element and how far short that falls. Running out of piles is a normal move to the next step.

### Pickaxes in `auto`

`auto` buys up to 3 Crimbonium pickaxes a leg from Uncle P and digs them, along with up to 3 you already own. Digging uses no adventures. `nopicks` skips this step. `max N` limits adventures only, so it doesn't stop purchases.

- **Limits per leg:** 1,000,000 Meat a pick and 2,800,000 in total, coupons included. Picks bought by hand or with `mine run` count. Running `auto` again doesn't raise the allowance.
- **Daily cap:** 6, enough for two legs. A cap set with `doombo mine cap` applies instead.
- **Discounts:** Five Finger Discount, discount pants and post-holiday sale coupons. Never sleaze jelly or toast. If a coupon can't be bought, it tries once more at a fresh price, as long as that costs less than the coupon saves. After that it prices the pick without a coupon, and skips the remaining picks if that passes a limit. `mine run` does the same.
- **Walls:** next to elemental areas whose Proclamation you don't have, farthest from the centre first. Once you have all five, diamond areas. After a rare find it digs the neighbouring walls.
- **Windfall:** if a dig gives 11 or 111 picks, digging stops. `auto` leaves more than 3 held picks alone until you dig them with `doombo mine run 0 0 N`.
- **Failures:** an unverifiable price, a bad wall or no walls only ends the digging. An unverified purchase or a changed character state stops `auto`.

| Command | What it does |
|---|---|
| `doombo mine proclaimed hot cold` | Mark Proclamations you already used, so those areas are skipped. Owned ones are found automatically. |
| `doombo mine proclaimed none` | Clear the list. |

## Elemental pile farming

Run `doombo map` before farming or mining, and after new areas open. It downloads only what changed since the last run; `doombo map full` starts over. It reads pages and spends nothing. Each download is checked against the saved map: if the rooms disagree, the saved map is kept, and if only the walls disagree, the saved map's unopened walls are kept. Rooms behind a closed guard tower are saved as locked. The relay importer still works as a backup.

The pile scanner reads the saved map, skips today's logged pickups, and checks live prompts. A preview can open and leave choices and cache requirements. It never equips gear, casts, consumes items or collects.

| Command | Effect |
|---|---|
| `doombo gems preview all scan 5 buffs potions` | Check up to five candidates per element and simulate available boosts. |
| `doombo gems survey all scan 10 buffs` | Temporarily lower resistances, check up to ten unmeasured locations per element, restore equipment and rank reachable piles. No pickups or casts. |
| `doombo gems run all 5 each 1 reserve 50 buffs` | Spend at most five adventures, one per element, leaving at least 50. Allow resistance skills. |
| `doombo gems run stench 3 min 60 scan 10` | Use gear only, check up to ten Stench sites and attempt up to three qualifying pickups. |
| `doombo gems run hot 1 buffs potions` | Allow MP and one owned Hot resistance potion for a single pickup. |

Replace `all` with `hot`, `cold`, `stench`, `spooky` or `sleaze`. The number after the element is a required total adventure cap for runs. Reserve defaults to zero. Each defaults to the total cap. The default scan checks at least five sites per element when available, scaling with the requested turns. Set `scan 999` to consider the entire current snapshot, which may be hundreds of requests. Known unreachable requirements are skipped. Runs can finish below the cap.

Both `survey` and `run` temporarily dismiss a resistance familiar (Exotic Parrot, Gross Prophet or a Soul) when equipped and minimize resistance with gear. Active effects stay on. The script checks the outfit after restoring it and before any collection. Use `preview` to leave gear alone. Surveys prioritize new locations and include cached requirements in the ranking. A survey does not recheck availability of cached rooms. Runs verify live offers before collecting.

The script ranks by twice the required resistance. Two Cold tests yielded 102 sapphires at a requirement of 51. Hot and Stench yielded 88 and 84 at 44 and 42 respectively. If the requirement is still hidden, an eligible prompt provides an upper bound. For unknowns, the distance ranking hint is capped at twice that bound. A positive `min` excludes unknowns and applies to estimated yield. In all-element mode, the highest estimate wins, with fewer pickups breaking ties. Use `each 1` for one per element.

The maximizer considers the Exotic Parrot, Gross Prophet and the five Soul familiars you own and picks the strongest for each element. A Soul is used only once KoLmafia knows its resistances. Until then Doombo says it is skipping it. With `buffs`, the script can cast Elemental Saucesphere, Astral Shell and Scarysauce with available MP. With `potions`, it may consume at most one owned resistance item per element if needed (ice cube from Hell, charred bunting, ultraconcentrated patchouli oil, twice-burned ashes or sinful perfume). There is no shopping step. A stale site can still cost a buff. The script attempts to restore the starting familiar and outfit on exit.

Every submission requires the correct element, gem, choice 1652 and pickup option. The script records the attempt before submitting, checks the exact gem inventory gain and one adventure spent, then logs the actual yield. Unverified attempts remain pending in the character's `piles.txt` ledger and are skipped until reviewed. Piles are once per player, ever, so any pile in the ledger (from any day or ascension) is never visited again. Pile runs work while overdrunk, which makes them a good pre-ascension use of leftover adventures. A Date With Tomorrow blocks live runs until rollover pays it out.

## Combat and farming

| Example | What it does |
|---|---|
| `doombo burn 50 rotate 10 all` | Leave 50 adventures. Attempt up to ten fights in fully bold rooms and show all net item gains after each win. |
| `doombo burn 50 balance 20 gems` | Favor the least-stocked Hell gem, including amethyst. Report gems only. |
| `doombo burn 50 cold 5 doombo zone quarry` | Target the best bold match in a Cold Quarry for infernal chisels and show event drops. |
| `doombo burn output doombo` | Save a per-character output default. Options are `quiet`, `all`, `doombo` and `gems`. A trailing output mode overrides it for one run. |
| `doombo plan` | Show gem inventory, shop items, shortages, shards and claim status. |
| `doombo goal cold 100` | Set the sapphire target. Inventory, closet and storage count. Use `all` to set all six targets. |
| `doombo burn 50 goals 10 doombo` | Prioritize the largest remaining gap. Stop when routed goals are met or a limit is reached. |
| `doombo drops` | List 26 zone drops, inventory and example commands. |
| `doombo farm veins 50 3 cold` | Collect up to three ordinary Cold veins. Expect a turn per success. |
| `doombo farm meat 50 1` | Carve one Meat mound with 50 adventures reserved. |
| `doombo piles cold 5` | Rank five distant piles and compare known requirements with simulated gear. |
| `doombo inspect 573,541` | Inspect a saved POI. This sends no option selection. |
| `doombo sea` | Preview the optional Sea adapter. Adding `turns=N` authorizes that many fights. |
| `doombo log 2` | Summarize two session logs and show today's counted purchases. Omit 2 for today. |

Use `default`, `hot`, `cold`, `stench`, `spooky` or `sleaze` as a region. With no fight limit the burn can spend down to the reserve. Rotation uses three bold letters. A named region, balance or goals accepts a two-letter fallback. A specific zone request prioritizes that drop and accepts fewer matches. The filters affect Doombo's own reporting. KoLmafia still prints its usual combat messages. The event filter uses known item ID ranges and may need updates for later releases.

The ordinary vein and mound commands verify a matching live form, the recorded one-adventure label, option 1, state and reward. Veins and mounds are once per player, ever: any location in the character's `harvest.txt` journal is skipped on every later day and ascension. Like piles, they can be collected while overdrunk; combat burns cannot. An ambiguous result stops the run. Other locations can be searched by name, for example `doombo sober demon` or `doombo cold tub`. The search prints at most 50 matches. Use `doombo scan` for counts.

## Mining

Run `doombo mine` for a live price, inventory, daily counter and wall inspection. This does not buy or dig. The saved map comes from `doombo map`. Refresh it if too many walls have already been opened.

| Command | Effect |
|---|---|
| `doombo mine cap 5` | Set the per-character paid pick limit, 0 through 10. Five is the default. Zero disables purchases. |
| `doombo mine run 0 0 5` | Dig up to five times with owned picks only. |
| `doombo mine run 0 0 1 cold` | Pick a wall adjacent to a saved Cold zone. The new room can have a different element. |
| `doombo mine run 1000000 3000000 5` | Allow up to 1M per pick and 3M total for this invocation, with at most five digs. |
| `doombo mine run 1000000 3000000 5 adjacent` | Same limits, but after a rare outcome (+10 or +110 picks, 66+ Helletite, or a proclamation, grimoire, crown, scepter or jigsaw piece) dig the neighbouring saved walls first. Players report rares cluster; this is unconfirmed. Follow-ups are logged in `clusters.txt`. |
| `doombo bolds` | List combat rooms matching all three initials. |
| `doombo gems` | Summarize the saved map, resistance and combat options by region. |
| `doombo gems cold` | Simulate gear for one element without changing outfits. Also accepts hot, spooky, stench or sleaze. |

## Flipping pickaxes

`doombo flip` buys pickaxes from Uncle P's and lists them in your mall store. It is not part of `auto` or LoopTheSea.

| Command | Effect |
|---|---|
| `doombo flip preview [PICKS]` | Show the plan: the cheapest pickaxe in another store, the listing price, each pick's cost with its coupon, the profit per pick and where buying would stop. Buys and lists nothing. |
| `doombo flip [PICKS]` | Buy up to PICKS picks (default 5, at most 99) and list each one as soon as it arrives. |
| `doombo flip keep N` | Set how many picks are never listed (default 1). Picks in the display case count first. |

Each pick is bought only while its cost, coupon included, is at least 100,000 Meat under the listing price. Buying also stops when a pick would leave less than 1,000,000 Meat on hand. The listing price is one Meat under the cheapest pick in another store, from a fresh mall search before each listing. Your own listing is skipped, so flip never undercuts itself. If the market falls below a pick's cost plus 100,000, the picks are listed at that floor instead.

Purchases reuse the `mine run` checks: the live Uncle P tier must match the discounts, pants are worn for the discount, and a held coupon is used first. Another coupon is bought only when it costs less than the 10% it saves. Flip's picks count in the leg's pickaxe record, so later picks in the leg cost more for `auto` and `mine run` too. They also count in the daily purchase record, so after a flip `auto` and `mine run` usually buy no more picks that day. Flip itself ignores the `mine cap` limit.

Picks you already hold above the reserve are listed too. Picks in inventory can be destroyed by inventory cleaners, so keep the reserve in the display case: `display put 1 Crimbonium pickaxe`.

Flip stops without buying if Uncle P's price can't be verified, no other store sells picks, you have no mall store, or Meat is low.

## Spending rules

The full syntax is `doombo mine run MAX_PICK_PRICE TOTAL_MEAT MAX_DIGS [jelly|toast] [REGION]`. Run `doombo update` for recently opened room IDs. The script skips those rooms, recent logged submissions and walls previously submitted by the script. A server reply that shows no shard and no clear stale-wall explanation ends the run. Check the printed response before trying another wall.

Use whole numbers without commas. The two Meat limits and dig count apply per invocation. The daily count survives ascension and uses the larger of today's recognized Uncle P purchases in the KoLmafia session log and the script's dated reservations. An interrupted purchase can count against the limit. Purchased picks count even if the intended wall goes stale. Existing picks and bonus drops count only when used toward the dig limit.

The run uses inventory first, then checks discount pants, Five Finger Discount and sale coupons. It can buy one coupon at a time when cheaper than the saving. Append `jelly` or `toast` to authorize purchasing and consuming the corresponding discount item when economical and capacity allows. This uses spleen or fullness. Without either flag, the script leaves organ capacity alone. All purchased supplies count against the total. Existing supplies can be consumed without adding a Meat charge.

The shop quote is checked immediately before ordering one pick. Avoid simultaneous shopping or other scripts. KoL does not provide an atomic quote lock. A changed price may leave a consumed coupon or jelly without a purchase. The script attempts to restore pants on exit, checks inventory after digs, and stops on ambiguous results. It never submits a Helletite donation. Hold shards until after ascension.

Resistance projections are simulations. The farthest pile is a scouting target, with no guarantee of availability or sufficient resistance. The gem and bold reports do not adventure or collect.

## Locket and Chest Mimic

| Command | Effect |
|---|---|
| `doombo locket` | Registered labyrinth demons out of 26, and the nearest saved room for each missing one. No turns. |
| `doombo burn 50 locket 10` | Fight in the rooms that cover the most missing demons, wearing the Combat Lover's locket. Ordinary burns also wear an owned locket while the room has unregistered demons. |
| `doombo mimic` | Chest Mimic experience, eggs made (of 11) and donated (of 3) today, labyrinth eggs held, and which demons are already unlocked at the bank. No turns. |
| `doombo burn 50 cold 5 mimic` | Burn with the Chest Mimic and lay one egg per fight against labyrinth demons the bank still needs, while eggs held of that demon plus today's donations stay under 3. Restores the starting familiar. |
| `doombo mimic donate` | Donate held labyrinth-demon eggs the bank still needs, up to 3 a day, through `c2t_megg donate`. |

Donations use the third-party c2t_megg script, which must be installed. Its list of unlocked monsters (`data/c2t_megg_maxlist.txt`) is refreshed whenever you open the Mimic DNA Bank or run `c2t_megg update`. Doombo journals each donation in `mimic.txt` before calling it, checks that the donation counter and the egg count moved together, and never retries an unverified donation. Eggs of other monsters are never donated. A demon KoLmafia can't identify by id (the 1-Horned Demon in r29527) is skipped, because c2t_megg would donate a random egg instead; donate those by hand.

## Game mechanics Doombo relies on

These come from player reports in the event channel and the KoL wiki. Treat the unconfirmed ones as working assumptions.

- **Second bonanza after ascending.** The giant vein bonanza is once per day per ascension, so you can collect again after ascending the same day. Doombo keys its claim record by day and ascension count, so `doombo bonanza` already allows the second claim. `doombo update` only checks, and says so when it sees an offer.
- **Bonanza collects diamonds only.** `doombo bonanza` tries veins the saved map places in the Default region, newest first. If none has an offer it collects nothing. `doombo bonanza any` accepts any gem. Run `doombo map` first so new veins have a region.
- **Bonanza and A Date With Tomorrow.** Collecting costs one adventure, which ends the effect, so `doombo bonanza` refuses while it is active. `doombo bonanza override` collects anyway. It applies to that one collection only.
- **After rollover.** The effect stays until a turn is spent, even though its adventures are already paid. Doombo stops protecting it when today's session log proves it is left over: the first login of the game day already listed it and no dates were eaten since. Without that proof, such as no log for today or a KoLmafia session left open through rollover, it stays protected. Then use `doombo bonanza override`, or remove the effect yourself.
- **Abuela's chrysalis takes all your Helletite** the moment you click it, with no confirmation prompt. Doombo never visits it. Contribute by hand only when you mean to hand over everything.
- **Combat gem drops scale with distance** from the centre: roughly 26% near it and 48–100% far out. Burns and the `gems` report pick the farthest room among those with the same bold score. Event item drops appear to decay per item type the more you farm them, but nobody has measured it yet.
- **Pick price.** Uncle P charges `(1,000,000 + 100,000 × x) × (1 − D/100)` Meat, where `x` is the number of picks bought so far and `D` is your total discount. `x` resets at rollover and on ascension. Discounts stack as coupon + Travoltan trousers or designer sweatpants + **one** of sleaze jelly or sleaze toast; jelly and toast do not stack with each other.
- **A name change starts fresh state.** Doombo's per-character files are named `data/doombo26_<name>_*.txt` from your character name in lowercase. After a rename, rename those files to the new name to keep your map, claims, journals and purchase history.
