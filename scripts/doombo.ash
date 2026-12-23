script "doombo";

string prefix() {
    return "doombo26_" + to_lower_case(my_name()) + "_";
}

// Wet dates pay out at rollover, but the effect stays until a turn is spent.
// Proof that it is left over: today's log opens with KoLmafia's daily resets (the
// first login of the game day), that login's snapshot already lists the effect,
// and no dates were eaten since. Yesterday's log proves nothing, because a session
// left open through rollover keeps writing to it. Without proof, return false.
boolean date_leftover() {
    string log = "";
    foreach i, text in session_logs(1) log = text;
    if (find(create_matcher("(?im)^eat [0-9]+ piles? of wet dates|acquire an effect: A Date With Tomorrow", log))) return false;
    int login = index_of(log, "Initializing session for");
    int snapshot = index_of(log, "Player Snapshot");
    if (login < 0 || snapshot < login) return false;
    string header = substring(log, login, snapshot);
    if (last_index_of(header, "Initializing session for") > 0) return false;
    int resets = 0;
    matcher daily = create_matcher("(?m)^Preference _\\w+ changed from [^\\r\\n]+ to (?:0|false)\\r?$", header);
    while (find(daily)) resets += 1;
    if (resets < 10) return false;
    int effects = index_of(log, "> effects", snapshot);
    int modifiers = index_of(log, "> modifiers", snapshot);
    if (effects < 0 || modifiers < effects) return false;
    return find(create_matcher("(?m)^A Date With Tomorrow\\b", substring(log, effects, modifiers)));
}

boolean date_noted = false;

// The one check for whether spending a turn would lose rollover adventures.
boolean date_protected() {
    if (have_effect($effect[A Date With Tomorrow]) == 0) return false;
    if (!date_leftover()) return true;
    if (!date_noted) print("A Date With Tomorrow is left over from before rollover. Not protecting it.");
    date_noted = true;
    return false;
}

// Return true only for an unresolved same-day ascension.
boolean claim_status() {
    string [string] claims;
    file_to_map(prefix() + "claims.txt", claims);
    string day = today_to_string();
    foreach key, details in claims
        print("Recorded claim " + key + " (ascension) " + details);
    string current = day + "/" + my_ascensions();
    if (claims contains current) {
        print("Already claimed this ascension today. Skip collection.", "blue");
        return false;
    }
    string [string] results;
    file_to_map(prefix() + "eligibility.txt", results);
    if (results contains ("pending/" + day)) {
        print("Unverified bonanza submission " + results["pending/" + day] + ". Check the session log before retrying.", "red");
        return false;
    }
    if (results contains current) {
        print("Bonanza check " + current + "  " + results[current], "blue");
        return false;
    }
    foreach key in claims {
        if (starts_with(key, day + "/") && to_int(substring(key, length(day) + 1)) < my_ascensions()) {
            print("Claimed before ascension today. Eligibility pending. doombo update checks, doombo bonanza collects.", "orange");
            return true;
        }
    }
    print("No local claim recorded today. Server eligibility unknown.");
    return false;
}

record room {
    string state;
    string code;
    int element_id;
    string zone;
    string poi;
};

// Bonanza feed only. Do not rewrite the full Accessible Mode snapshot.
// -1 holds the server cursor. Room IDs hold 0 for baseline or the first
// update sequence in which we saw the vein. Keep old IDs to deduplicate.
void seed_veins(int [int] feed) {
    string [int] manifest;
    if (!file_to_map(prefix() + "current.txt", manifest) || manifest[0] == "") return;
    string [int] meta = split_string(manifest[0], ",");
    if (count(meta) != 4) abort("Invalid snapshot index.");
    room [int] rooms;
    int total = to_int(meta[2]);
    int seen = 0;
    for part from 0 to (total - 1) / 5000 {
        clear(rooms);
        if (!file_to_map(prefix() + meta[0] + "_" + part + ".txt", rooms)) abort("Missing snapshot part.");
        seen += count(rooms);
        foreach id, r in rooms if (r.poi == "Giant Vein of Gems") feed[id] = 0;
    }
    if (seen != total) abort("Snapshot size mismatch.");
}

// Region (element_id) of each wanted room in the saved snapshot. Missing rooms stay absent.
int [int] snapshot_regions(boolean [int] wanted) {
    int [int] found;
    string [int] manifest;
    if (count(wanted) == 0 || !file_to_map(prefix() + "current.txt", manifest) || manifest[0] == "") return found;
    string [int] meta = split_string(manifest[0], ",");
    if (count(meta) != 4) return found;
    room [int] rooms;
    for part from 0 to (to_int(meta[2]) - 1) / 5000 {
        clear(rooms);
        if (!file_to_map(prefix() + meta[0] + "_" + part + ".txt", rooms)) return found;
        foreach id in wanted
            if ((rooms contains id) && rooms[id].state == "fight" && rooms[id].element_id > 0) found[id] = rooms[id].element_id;
    }
    return found;
}

// Within a batch: diamond (Default region) first, unknown region next, elemental last.
int vein_region_rank(int [int] region, int id) {
    if (!(region contains id)) return 1;
    return region[id] == 1 ? 0 : 2;
}

int vein_distance_squared(int id) {
    int x = id % 1333 - 666;
    int y = id / 1333 - 666;
    return x * x + y * y;
}

void filter_ids(string json, string field, boolean [int] excluded) {
    matcher m = create_matcher('"' + field + '" *: *\\[([0-9, ]*)\\]', json);
    if (!find(m)) abort("Missing or invalid " + field + " list. Cursor unchanged.");
    matcher ids = create_matcher("[0-9]+", group(m, 1));
    while (find(ids)) excluded[to_int(group(ids, 0))] = true;
}

// Index just past the JSON array that starts at index at, or -1. Strings are skipped,
// so brackets in room names do not count.
int array_end(string json, int at) {
    if (at >= length(json) || char_at(json, at) != "[") return -1;
    matcher tok = create_matcher('"(?:[^"\\\\]|\\\\.)*"|[\\[\\]]', substring(json, at));
    int depth = 0;
    while (find(tok)) {
        string t = group(tok, 0);
        if (t == "[") depth += 1;
        else if (t == "]") {
            depth -= 1;
            if (depth == 0) return at + end(tok);
        }
    }
    return -1;
}

// The feed's "more" flag, read by key after the room list. Missing means false.
boolean feed_more(string json, int at) {
    matcher m = create_matcher('[,{]\\s*"more"\\s*:\\s*(true|false)\\s*[,}]', substring(json, at));
    return find(m) && group(m, 1) == "true";
}

// Fields KoL may leave out of the feed: read them when present.
void optional_ids(string json, string field, boolean [int] excluded) {
    if (contains_text(json, '"' + field + '"')) filter_ids(json, field, excluded);
}

string vein_result(string html) {
    string plain = to_lower_case(replace_all(create_matcher("(?is)<script.*?</script>|<style.*?</style>|<[^>]*>", html), " "));
    plain = replace_all(create_matcher("\\s+", plain), " ");
    // The game still renders the collection button when blocked.
    if (contains_text(plain, "you already experienced a bonanza today"))
        return "BLOCKED - the daily bonanza limit is active.";
    if (!contains_text(plain, "you found a huge vein of gems! it's a real bonanza! adventure again:") ||
        !find(create_matcher("(?i)name=['\"]?whichchoice['\"]?\\s+value=['\"]?1658\\b", html)) ||
        !find(create_matcher("(?i)name=['\"]?option['\"]?\\s+value=['\"]?1\\b", html)) ||
        !contains_text(html, "Take a Bunch (1 Adventure)") ||
        contains_text(to_lower_case(html), "disabled") ||
        contains_text(plain, "already") || contains_text(plain, "depleted") ||
        contains_text(plain, "exhausted") || contains_text(plain, "nothing left"))
        return "";
    return "OFFER SHOWN - no daily warning seen. Reset unconfirmed until collection.";
}

// An offer seen by a check is not collected. Say how to take it.
void offer_hint() {
    string [string] results;
    file_to_map(prefix() + "eligibility.txt", results);
    if (!starts_with(results[today_to_string() + "/" + my_ascensions()], "OFFER SHOWN")) return;
    if (date_protected())
        print("Not collected. Run doombo bonanza override to collect. It costs one adventure and ends A Date With Tomorrow.", "orange");
    else print("Not collected. Run doombo bonanza to collect. It costs one adventure.", "orange");
}

boolean can_collect() {
    string day = today_to_string();
    string key = day + "/" + my_ascensions();
    string [string] claims;
    string [string] results;
    file_to_map(prefix() + "claims.txt", claims);
    file_to_map(prefix() + "eligibility.txt", results);
    if (my_adventures() < 1) {
        print("Bonanza collection needs one adventure.", "orange");
        return false;
    }
    return !(claims contains key) && !(results contains ("pending/" + day))
        && !starts_with(results[key], "BLOCKED");
}

string excerpt(string html);

void collect_vein(string current, string xy) {
    if (!can_collect() || current != today_to_string() + "/" + my_ascensions() ||
        current_round() != 0 || (handling_choice() && last_choice() != 1658))
        abort("State changed. Bonanza submission cancelled.");
    string filename = prefix() + "eligibility.txt";
    string [string] results;
    file_to_map(filename, results);
    // Keep a day-wide interlock if the request is interrupted or ambiguous.
    string pending = "pending/" + today_to_string();
    results[pending] = current + " at " + xy;
    if (!map_to_file(results, filename)) abort("Cannot journal bonanza request.");
    int [int] stock;
    for id from 12416 to 12421 stock[id] = item_amount(to_item(id));
    string response = visit_url("choice.php?whichchoice=1658&option=1&pwd", true);
    // Trust the gems that arrive, not the wording. It differs for the last 100 gems of a vein.
    int got = 0;
    item gem;
    foreach id, n in stock {
        int gain = item_amount(to_item(id)) - n;
        if (gain <= got) continue;
        got = gain;
        gem = to_item(id);
    }
    if (got == 0) {
        if (starts_with(vein_result(response), "BLOCKED")) {
            results[current] = "BLOCKED - daily limit at " + xy;
            remove results[pending];
            if (!map_to_file(results, filename)) abort("Cannot save daily restriction.");
            print(results[current], "orange");
            return;
        }
        abort("Unverified result at " + xy + ". No retry today. Check the session log. " + excerpt(response));
    }
    string [string] claims;
    string ledger = prefix() + "claims.txt";
    file_to_map(ledger, claims);
    claims[current] = to_string(got, "%,d") + " " + gem + " at " + xy;
    if (!map_to_file(claims, ledger)) abort("Bonanza acquired but claim save failed. Check session log.");
    remove results[pending];
    remove results[current];
    if (!map_to_file(results, filename)) print("Claim saved, but journal cleanup failed.", "orange");
    print("Collected " + claims[current] + " (" + current + ")", "green");
}

void check_eligibility(int [int] hits, boolean collect) {
    if (handling_choice() || current_round() != 0 || to_int(get_property("choiceAdventure1658")) != 0) {
        print("Skipping bonanza check during combat, a choice, or configured choice 1658 automation.", "orange");
        return;
    }
    string current = today_to_string() + "/" + my_ascensions();
    string filename = prefix() + "eligibility.txt";
    string [string] results;
    file_to_map(filename, results);
    int checked = 0;
    foreach rank, id in hits {
        string attempt = current + "/" + id;
        if (results contains attempt) continue;
        if (checked >= 5) {
            print("Checked five candidates. Run doombo bonanza again to continue.", "orange");
            return;
        }
        checked += 1;
        string xy = (id % 1333 - 666) + "," + (id / 1333 - 666);
        int turns = my_adventures();
        string html = visit_url("crimbo26.php?action=poi&pos=" + xy + "&page=1", false);
        string outcome = vein_result(html);
        if (turns != my_adventures() || current != (today_to_string() + "/" + my_ascensions()))
            abort("Adventure count, day or ascension changed during inspection. Result discarded.");
        if (collect && starts_with(outcome, "OFFER SHOWN")) {
            collect_vein(current, xy);
            return;
        }
        if (handling_choice() && last_choice() == 1658)
            visit_url("crimbo26.php?action=leave", false);
        if (outcome != "") results[current] = outcome + " At " + xy;
        else if (contains_text(html, "A Giant Vein of Gems")) results[attempt] = "Inconclusive at " + xy;
        print("Bonanza check at " + xy + "  " + (outcome == "" ? "Inconclusive." : outcome));
        if (!map_to_file(results, filename)) abort("Could not save bonanza check.");
        if (!collect) offer_hint();
        if (collect && outcome == "" && (results contains attempt) && !handling_choice() && current_round() == 0) continue;
        return;
    }
    print("No untested vein left to check. Nothing collected. Run doombo map for newer veins.");
}

// wanted_region: collect only from veins the saved map places there. 1 is diamonds, 0 accepts any gem.
void update_veins(boolean inspect, boolean collect, int wanted_region) {
    string filename = prefix() + "veins.txt";
    int [int] feed;
    file_to_map(filename, feed);
    if (!(feed contains -1)) {
        seed_veins(feed);
        string html = visit_url("crimbo26.php", false);
        matcher live = create_matcher('var LIVE = [^;]*?"since":([0-9]+)', html);
        if (!find(live)) abort("No Labyrinth cursor. Check access to the map.");
        feed[-1] = to_int(group(live, 1));
        print("Starting with the current map feed. Earlier discoveries are not replayed.");
    }
    // A claimed vein may be absent from the accessible snapshot.
    string [string] claims;
    file_to_map(prefix() + "claims.txt", claims);
    foreach key, details in claims {
        matcher coords = create_matcher(" at (-?[0-9]+),(-?[0-9]+)$", details);
        if (find(coords)) {
            int claimed = (to_int(group(coords, 2)) + 666) * 1333 + to_int(group(coords, 1)) + 666;
            feed[claimed] = 0;
        }
    }
    boolean [int] opened;
    file_to_map(prefix() + "opened.txt", opened);
    int before = feed[-1];
    int since = max(0, before - 50);
    boolean [int] excluded;
    boolean [int] fresh;
    boolean more = true;
    int pages = 0;
    while (more && pages < 10) {
        string json = visit_url("crimbo26.php?action=updates&since=" + since + "&mine=1", false);
        pages += 1;
        matcher header = create_matcher('^ *[{]"seq":([0-9]+),"rooms":', json);
        int stop = find(header) ? array_end(json, end(header)) : -1;
        if (stop < 0 || !find(create_matcher("[}]\\s*$", json)))
            abort("Unexpected updates response. Cursor unchanged.");
        int seq = to_int(group(header, 1));
        more = feed_more(json, stop);
        if (seq < feed[-1] || (more && seq <= since)) abort("Unexpected feed sequence. Cursor unchanged.");
        clear(excluded);
        filter_ids(json, "spent", excluded);
        optional_ids(json, "acchidden", excluded);
        string batch = substring(json, end(header), stop);
        if (!starts_with(batch, "[") || !ends_with(batch, "]")) abort("Invalid room list. Cursor unchanged.");
        matcher revealed = create_matcher('\\[([0-9]+),[0-9]+,[0-9]+,[0-9]+,', batch);
        while (find(revealed)) opened[to_int(group(revealed,1))] = true;
        matcher veins = create_matcher('\\[([0-9]+),[0-9]+,[0-9]+,13,', batch);
        int ordinal = 0;
        while (find(veins)) {
            ordinal += 1;
            int id = to_int(group(veins, 1));
            if (id >= 1333 * 1333) abort("Invalid room ID. Cursor unchanged.");
            if (feed contains id) continue;
            feed[id] = seq;
            // Negative keys below -1 store the order within the response.
            feed[-2 - id] = ordinal;
            fresh[id] = true;
        }
        feed[-1] = seq;
        since = seq;
    }
    if (!map_to_file(opened, prefix() + "opened.txt")) abort("Cannot save opened rooms.");
    if (!map_to_file(feed, filename)) abort("Unable to save bonanza feed.");
    print("Bonanza feed " + before + " to " + feed[-1] + " in " + pages + " update request(s).");
    int [int] hits;
    int hidden = 0;
    foreach id, first in feed {
        if (id < 0 || first == 0) continue;
        if (excluded[id]) {
            if (fresh[id]) hidden += 1;
            continue;
        }
        hits[count(hits)] = id;
    }
    // Known diamond veins come first whatever their batch, newest first. The
    // rest follow by newest batch, then distance. The feed row has no element, so
    // the region comes from the saved snapshot when the room is in it.
    boolean [int] wanted;
    foreach rank, id in hits wanted[id] = true;
    int [int] region = snapshot_regions(wanted);
    string [int] vein_gem = {2:"hot", 3:"cold", 4:"stench", 5:"spooky", 6:"sleaze"};
    sort hits by -feed[-2 - value];
    sort hits by -vein_distance_squared(value);
    sort hits by vein_region_rank(region, value);
    sort hits by -feed[value];
    sort hits by (vein_region_rank(region, value) == 0 ? 0 : 1);
    print((count(fresh) - hidden) + " new candidates, " + hidden + " new spent/hidden. " + count(hits) + " tracked candidates. Gem counts unknown.");
    foreach rank, id in hits {
        if (rank >= 20 && !fresh[id]) continue;
        print((fresh[id] ? "NEW " : "Seen ") + (id % 1333 - 666) + "," + (id / 1333 - 666) + "  batch " + feed[id] +
            "  " + ((region contains id) ? (region[id] == 1 ? "diamond" : vein_gem[region[id]]) : "region unknown") +
            "  distance " + round(vein_distance_squared(id) ** 0.5));
    }
    if (more) print("More pages remain. Repeat the command to continue.", "orange");
    else if (inspect && collect && wanted_region > 0) {
        int [int] matches;
        int unknown = 0;
        foreach rank, id in hits {
            if (region[id] == wanted_region) matches[count(matches)] = id;
            else if (!(region contains id)) unknown += 1;
        }
        if (count(matches) > 0) check_eligibility(matches, true);
        else if (wanted_region > 1) print("No known " + vein_gem[wanted_region] + " bonanza vein.");
        else print("No known diamond vein. Nothing collected. " + unknown + " veins have no region yet: run doombo map to label them, or run doombo bonanza any to accept any gem.", "orange");
    }
    else if (inspect) check_eligibility(hits, collect);
}

int bold_count(string code) {
    if (length(code) != 3) return 0;
    string initials = substring(to_lower_case(my_name()), 0, min(3, length(my_name())));
    int matches = 0;
    for i from 0 to 2
        if (contains_text(initials, substring(code, i, i + 1))) matches += 1;
    return matches;
}

boolean all_bold(string code) {
    return bold_count(code) == 3;
}

void rare_inventory() {
    print("Inventory: " + item_amount(to_item(12415)) + " Crimbonium pickaxes.");
    int [int] books = {0:12425, 1:12430, 2:12435, 3:12440, 4:12445, 5:12450, 6:12507};
    foreach i, book in books {
        item tome = to_item(book);
        skill ability = to_skill(i == 6 ? 255 : 256 + i);
        string stock = tome == $item[none] ? "Grimoire of " + replace_string(to_string(ability), " Enthusiast", "") + ": item unknown to Mafia." :
            tome + ": " + item_amount(tome) + " in inventory.";
        print(stock + " " + ability + (have_skill(ability) ? " learned." : " unavailable."));
    }
    for i from 12501 to 12508 if (i != 12507 && to_item(i) != $item[none] && item_amount(to_item(i)) > 0)
        print("Also holding " + to_item(i) + " x" + item_amount(to_item(i)));
    print("Mine for Wrath. All-bold rooms below favor combat gems. A pickaxe bonus is unproven.");
}

// Only mine run spends resources. No mining mode visits the Chrysalis.
// Keep Helletite through ascension so contributions count on the later leg.
string mine_text(string html) {
    string plain = replace_all(create_matcher("(?is)<script.*?</script>|<style.*?</style>|<[^>]*>", html), " ");
    return replace_all(create_matcher("\\s+", replace_string(plain, "&nbsp;", " ")), " ");
}

int pick_quote() {
    string shop = visit_url("shop.php?whichshop=unclep", false);
    matcher rows = create_matcher("(?is)<tr\\b[^>]*>(?:(?!<tr\\b).)*?Crimbonium pickaxe.*?</tr>", shop);
    if (!find(rows)) return 0;
    string row = group(rows, 0);
    if (find(rows) || !find(create_matcher("\\b1761\\b", row))) return 0;
    matcher cost = create_matcher("([0-9][0-9,]{4,})", mine_text(row));
    if (!find(cost)) return 0;
    int price = to_int(group(cost, 1));
    if (price <= 0 || find(cost)) return 0;
    return price;
}

void mine_quote() {
    int skill_cut = have_skill(to_skill(6035)) ? 5 : 0;
    int pants_cut = 0;
    int potential = 0;
    print("Five Finger Discount: " + skill_cut + "%. Equipped pants: " + equipped_item($slot[pants]));
    foreach gear in $items[Travoltan trousers, designer sweatpants, replica designer sweatpants] {
        boolean worn = equipped_item($slot[pants]) == gear;
        if (worn) pants_cut = 5;
        boolean ready = worn || (item_amount(gear) > 0 && can_equip(gear));
        if (ready) potential = 5;
        print(gear + ": " + (worn ? "equipped" : ready ? "wearable in inventory" :
            "inventory " + item_amount(gear) + ", closet " + closet_amount(gear) + ", storage " + storage_amount(gear)));
    }
    int coupons = item_amount($item[post-holiday sale coupon]);
    int black = have_effect($effect[Black Day]) > 0 ? 10 : 0;
    int active = skill_cut + pants_cut + black;
    int best = skill_cut + potential + (black > 0 || coupons > 0 ? 10 : 0);
    print("Post-holiday sale coupons: " + coupons + ". Black Day: " + black + "% (one purchase).");
    print("Remaining spleen: " + (spleen_limit() - my_spleen_use()) + ". Remaining fullness: " + (fullness_limit() - my_fullness()) + ".");
    print("Discount before jelly: " + active + "% active, " + best + "% with available gear and coupon.");
    int price = pick_quote();
    if (price <= 0) {
        print("Uncle P's pickaxe row unavailable. No price assumed.", "orange");
        return;
    }
    print("Live price: " + price + " Meat. Mafia catalog reference: 1000000 Meat before discounts.");
    // Infer the purchase tier only when the quote matches the documented schedule.
    int base = round(price * 100.0 / (100 - active));
    if (base < 1000000 || base % 100000 != 0 || have_effect($effect[Sleazy Jellied]) > 0) {
        print("Cannot verify the current discount tier. Use the live quote.", "orange");
        return;
    }
    print("Estimated base " + base + " Meat. Each purchase adds 100000 until rollover or ascension.");
    print("Next pick with available gear and coupon: " + (base / 100 * (100 - best)) + " Meat before consumable costs.");
    if (spleen_limit() > my_spleen_use() || fullness_limit() > my_fullness())
        print("With an additional one-use jelly discount: " + (base / 100 * (90 - best)) + " Meat before consumable costs.");
}

int daily_pick_cap() {
    string cap = get_property("doomboDailyPickCap");
    if (cap == "") return 5;
    return max(0, min(10, to_int(cap)));
}

int picks_today() {
    string day = today_to_string();
    int [string] ledger;
    file_to_map(prefix() + "purchases.txt", ledger);
    int logged = 0;
    foreach i, logtext in session_logs(1) {
        matcher orders = create_matcher("(?im)^buy ([0-9,]+) Crimbonium pickaxes? for [0-9,]+ each from Uncle P's Antiques", logtext);
        while (find(orders)) logged += to_int(group(orders, 1));
    }
    return max(logged, ledger[day]);
}

string [int] regions = {1:"default", 2:"hot", 3:"cold", 4:"stench", 5:"spooky", 6:"sleaze"};

string map_xy(int id) {
    return (id % 1333 - 666) + "," + (id / 1333 - 666);
}

string leg_key() { return today_to_string() + "/" + my_ascensions(); }

void protect_rollover() {
    if (date_protected())
        abort("Protecting A Date With Tomorrow. Finish rollover before spending turns.");
}

// Include manual and interrupted submissions. Opening a prompt alone does not count.
boolean [string] tried_walls() {
    boolean [string] tried;
    file_to_map(prefix() + "walls.txt", tried);
    foreach i, logtext in session_logs(2) {
        matcher submitted = create_matcher("(?m)^crimbo26[.]php[?]action=digchoice&pos=(-?[0-9]+,-?[0-9]+)[^\\r\\n]*\\R(?:(?!crimbo26[.])[^\\r\\n]*\\R){0,4}?Took choice 1650/1:", logtext);
        while (find(submitted)) tried[group(submitted,1)] = true;
    }
    return tried;
}

string excerpt(string html) {
    string plain = mine_text(html);
    plain = replace_all(create_matcher("(?i)(pwd|phash|password)\\s*[:=]\\s*\\S+|[a-f0-9]{24,}", plain), "[redacted]");
    return substring(plain, 0, min(420, length(plain)));
}

void inspect_mine() {
    boolean [string] tried = tried_walls();
    boolean [int] opened;
    file_to_map(prefix() + "opened.txt", opened);
    print("Uncle P purchases today: " + picks_today() + "/" + daily_pick_cap() + " across ascensions. Set with doombo mine cap 0-10.");
    if (handling_choice() || current_round() != 0) abort("Finish the current encounter before inspecting mining.");
    // r29527 can leave consumed pickaxes in its local inventory after choice 1650.
    if (!cli_execute("refresh inventory")) abort("Could not synchronize pickaxe inventory.");
    int turns = my_adventures();
    int meat = my_meat();
    int picks = item_amount(to_item(12415));
    int shards = item_amount(to_item(12463));
    print("Inspection only. Inventory: " + picks + " pickaxes, " + shards + " Helletite shards. Hold shards for after ascension.");
    mine_quote();
    string [int] manifest;
    file_to_map(prefix() + "current.txt", manifest);
    string [int] meta = split_string(manifest[0], ",");
    if (count(meta) != 4) print("Run doombo map to inspect excavation.");
    else if (get_property("choiceAdventure1650") != "" && get_property("choiceAdventure1650") != "0")
        print("Skipping wall inspection because choice 1650 automation is configured.", "orange");
    else {
        room [int] rooms;
        int probes = 0;
        boolean found = false;
        for part from 0 to (to_int(meta[2]) - 1) / 5000 {
            clear(rooms);
            if (!file_to_map(prefix() + meta[0] + "_" + part + ".txt", rooms)) abort("Missing snapshot part.");
            foreach id, r in rooms {
                if (r.state != "dig" || id < 0 || id >= 1333 * 1333) continue;
                if (handling_choice() || current_round() != 0) abort("Unexpected encounter. Stopping.");
                string xy = (id % 1333 - 666) + "," + (id / 1333 - 666);
                if (opened[id] || tried[xy]) continue;
                probes += 1;
                string html = visit_url("crimbo26.php?action=digchoice&pos=" + xy + "&page=1", false);
                found = contains_text(html, "Road Closed") || contains_text(html, "Crimbonium pickaxe");
                if (found) {
                    string plain = mine_text(html);
                    print("Wall " + xy + " " + substring(plain, 0, min(450, length(plain))));
                    if (contains_text(plain, "no Crimbonium pickaxes") && picks > 0)
                        print("Server reports zero usable pickaxes. Disregard the inventory count.", "orange");
                    matcher buttons = create_matcher("(?i)type=['\"]?submit['\"]?[^>]*?value=['\"]([^'\"]+)", html);
                    while (find(buttons)) print("Option: " + group(buttons, 1));
                    print("Recorded excavation action: choice 1650 option 1. No choice submitted.");
                }
                if (handling_choice() && last_choice() == 1650) visit_url("crimbo26.php?action=leave", false);
                if (found || probes >= 3 || handling_choice()) break;
            }
            if (found || probes >= 3 || handling_choice()) break;
        }
        if (!found) print("No recognizable excavation prompt. Refresh the saved map.", "orange");
    }
    print("Inspection changes: " + (my_meat() - meat) + " Meat, " + (my_adventures() - turns) + " adventures, " +
        (item_amount(to_item(12415)) - picks) + " picks, " + (item_amount(to_item(12463)) - shards) + " shards.");
}
 
record mining_run {
    int ceiling;
    int budget;
    int limit;
    string organ;
    int spent;
    int purchased;
    int daily;
    int digs;
    int start_turns;
    string leg;
    boolean rare;    // last confirmed dig had a rare outcome
    boolean windfall; // a dig gave 11 or 111 picks
    boolean gentle;  // auto: stop digging, not the whole run, when nothing is at stake
    int cap;         // daily paid pick cap for this run
    int worth;       // flip: most a pick may cost, coupon included (0 = no limit)
};

// Picks and Meat spent this leg, shared by mine run and auto. Values: "PICKS MEAT".
int leg_ledger(int field) {
    string [string] ledger;
    file_to_map(prefix() + "legpicks.txt", ledger);
    matcher m = create_matcher("^([0-9]+) ([0-9]+)$", ledger[leg_key()]);
    return find(m) ? to_int(group(m, field)) : 0;
}

void leg_charge(int picks, int meat) {
    string [string] ledger;
    file_to_map(prefix() + "legpicks.txt", ledger);
    ledger[leg_key()] = (leg_ledger(1) + picks) + " " + (leg_ledger(2) + meat);
    if (!map_to_file(ledger, prefix() + "legpicks.txt")) abort("Cannot save this leg's pickaxe record.");
}

// Nothing was bought or dug: abort a manual run, or end only auto's digging.
boolean mine_halt(mining_run run, string reason) {
    if (!run.gentle || current_round() != 0 || handling_choice()) abort(reason);
    print(reason + " No more digging this run.", "orange");
    return false;
}

void mine_guard(mining_run run) {
    string pref = get_property("choiceAdventure1650");
    if (current_round() != 0 || handling_choice() || (pref != "" && pref != "0"))
        abort("Mining requires idle play and manual choice 1650.");
    if (run.leg != today_to_string() + "/" + my_ascensions() || my_adventures() != run.start_turns)
        abort("Day, ascension or adventures changed. Stopping mining.");
}

item mining_pants() {
    item pants = equipped_item($slot[pants]);
    if ($items[Travoltan trousers, designer sweatpants, replica designer sweatpants] contains pants) return pants;
    foreach gear in $items[Travoltan trousers, designer sweatpants, replica designer sweatpants]
        if (item_amount(gear) > 0 && can_equip(gear)) return gear;
    return $item[none];
}

// Charge gross expenditures, never offset purchases with mining proceeds.
void charge_mine(mining_run run, int before, int maximum) {
    int paid = before - my_meat();
    if (paid > 0) run.spent += paid;
    if (paid <= 0 || paid > maximum || run.spent > run.budget)
        abort("Unexpected Meat change. Verify inventory and session log before continuing.");
}

int supply_price(item supply, int saving) {
    if (item_amount(supply) > 0) return 0;
    if (!can_interact()) return -1;
    int quote = mall_price(supply);
    return quote > 0 && quote < saving ? quote : -1;
}

// False means nothing was bought and no Meat moved. KoLmafia drops its cached
// search after a failed purchase, so the next mall_price() is a fresh one.
boolean acquire_supply(mining_run run, item supply, int quote) {
    if (item_amount(supply) > 0) return true;
    mine_guard(run);
    if (quote <= 0 || quote > min(run.budget - run.spent, my_meat())) abort("Discount supply exceeds budget.");
    int before = my_meat();
    int got = buy(1, supply, quote);
    if (got != 1 || item_amount(supply) < 1) {
        // Ask the server before believing that the purchase failed.
        if (!cli_execute("refresh inventory") || !cli_execute("refresh status")) abort("Cannot verify the " + supply + " purchase.");
        if (item_amount(supply) < 1) {
            if (my_meat() != before) abort("Unexpected Meat change without " + supply + ". Verify inventory and session log before continuing.");
            return false;
        }
    }
    charge_mine(run, before, quote);
    leg_charge(0, before - my_meat());
    return true;
}

boolean purchase_pick(mining_run run) {
    mine_guard(run);
    if (run.daily >= run.cap) {
        print("Daily pickaxe purchase cap reached.");
        return false;
    }
    if (run.ceiling == 0 || run.spent >= run.budget) return false;
    item pants = mining_pants();
    if (pants != $item[none] && equipped_item($slot[pants]) != pants && !equip($slot[pants], pants))
        return mine_halt(run, "Cannot equip discount pants.");
    int discount = (have_skill(to_skill(6035)) ? 5 : 0) + (pants == $item[none] ? 0 : 5);
    boolean black = have_effect($effect[Black Day]) > 0;
    boolean jelly = have_effect($effect[Sleazy Jellied]) > 0;
    if (black) discount += 10;
    if (jelly) discount += 10;
    int initial = pick_quote();
    int base = round(initial * 100.0 / (100 - discount));
    if (base < 1000000 || base % 100000 != 0 || base / 100 * (100 - discount) != initial)
        return mine_halt(run, "Cannot verify the live pickaxe tier and discounts. No purchase.");
    item coupon = $item[post-holiday sale coupon];
    int coupon_cost = black ? -1 : supply_price(coupon, base / 10);
    item extra = $item[none];
    if (!jelly && run.organ == "jelly" && my_spleen_use() < spleen_limit()) extra = $item[sleaze jelly];
    if (!jelly && run.organ == "toast" && my_fullness() + $item[toast with sleaze jelly].fullness <= fullness_limit())
        extra = $item[toast with sleaze jelly];
    int extra_cost = extra == $item[none] ? -1 : supply_price(extra, base / 10);
    int expected;
    int failures = 0;
    while (true) {
        expected = initial - (coupon_cost >= 0 ? base / 10 : 0) - (extra_cost >= 0 ? base / 10 : 0);
        int all_in = expected + max(0, coupon_cost) + max(0, extra_cost);
        print("Next pick: " + expected + " Meat, " + all_in + " with purchased discounts.");
        if (run.worth > 0 && all_in > run.worth) {
            print("Next pick would cost " + to_string(all_in, "%,d") + " Meat with discounts, more than the " +
                to_string(run.worth, "%,d") + " a flip allows. Stopping.");
            return false;
        }
        if (expected > run.ceiling || all_in > min(my_meat(), run.budget - run.spent)) return false;
        if (coupon_cost < 0 || acquire_supply(run, coupon, coupon_cost)) break;
        // Sold out or at the shop's daily limit. Retry once at a fresh price, then do without.
        failures += 1;
        int fresh = failures < 2 ? supply_price(coupon, base / 10) : -1;
        print("No " + coupon + " for sale at " + coupon_cost + " Meat. " +
            (fresh >= 0 ? "Trying again at " + fresh + "." : "Pricing the pick without one."), "orange");
        coupon_cost = fresh;
    }
    if (extra_cost >= 0 && !acquire_supply(run, extra, extra_cost)) abort("Could not obtain " + extra + " within the quoted price.");
    if (extra_cost >= 0 && !(run.organ == "toast" ? eat(1, extra) : chew(1, extra)))
        abort("Jelly discount failed. Stopping.");
    if (extra_cost >= 0 && my_adventures() > run.start_turns) run.start_turns = my_adventures();
    if (coupon_cost >= 0 && !use(1, coupon)) abort("Coupon failed. Stopping.");
    mine_guard(run);
    int price = pick_quote();
    if (price != expected || price > run.ceiling || price > min(my_meat(), run.budget - run.spent))
        return mine_halt(run, "Live price " + price + " disagrees with plan or exceeds limits. No pick purchased.");
    int before = my_meat();
    int picks = item_amount(to_item(12415));
    // Reserve the slot before submitting. An ambiguous purchase counts toward the cap.
    string ledger_file = prefix() + "purchases.txt";
    int [string] ledger;
    file_to_map(ledger_file, ledger);
    mine_guard(run);
    run.daily = max(run.daily, ledger[today_to_string()]);
    if (run.daily >= run.cap) return false;
    run.daily += 1;
    ledger[today_to_string()] = run.daily;
    if (!map_to_file(ledger, ledger_file)) abort("Cannot save daily purchase reservation.");
    leg_charge(1, price);
    visit_url("shop.php?whichshop=unclep&action=buyitem&whichrow=1761&quantity=1&pwd&ajax=1", true);
    if (!cli_execute("refresh inventory") || !cli_execute("refresh status")) abort("Cannot verify pickaxe purchase.");
    charge_mine(run, before, price);
    if (item_amount(to_item(12415)) != picks + 1) abort("Pickaxe purchase unverified. No retry.");
    run.purchased += 1;
    return true;
}

void close_wall() {
    if (handling_choice() && last_choice() == 1650) visit_url("crimbo26.php?action=leave", false);
}

boolean dig_wall(mining_run run, string xy, boolean [string] tried) {
    mine_guard(run);
    string url = "crimbo26.php?action=digchoice&pos=" + xy + "&page=1";
    string html = visit_url(url, false);
    if (!contains_text(html, "Road Closed")) return false;
    if (item_amount(to_item(12415)) == 0) {
        close_wall();
        if (!contains_text(to_lower_case(html), "no crimbonium pickaxes")) abort("Unexpected wall prompt. Refresh the map.");
        if (!purchase_pick(run)) {
            print("Pickaxe price or total budget limit reached.");
            return true;
        }
        mine_guard(run);
        html = visit_url(url, false);
    }
    if (!contains_text(html, "Road Closed")) return false;
    if (!find(create_matcher("(?i)name=['\"]?whichchoice['\"]?\\s+value=['\"]?1650\\b", html)) ||
        !find(create_matcher("(?i)name=['\"]?option['\"]?\\s+value=['\"]?1\\b", html)) ||
        !contains_text(html, "Dig through the crystal") || contains_text(to_lower_case(html), "no crimbonium pickaxes") ||
        contains_text(to_lower_case(html), "1 adventure") || (handling_choice() && last_choice() != 1650) ||
        current_round() != 0 || item_amount(to_item(12415)) < 1 || my_adventures() != run.start_turns ||
        run.digs >= run.limit || run.leg != today_to_string() + "/" + my_ascensions()) {
        close_wall();
        return !mine_halt(run, "Unverified excavation at " + xy + ". Nothing submitted.");
    }
    int [item] before_dig = get_inventory();
    int shards = item_amount(to_item(12463));
    int picks = item_amount(to_item(12415));
    int meat = my_meat();
    tried[xy] = true;
    if (!map_to_file(tried, prefix() + "walls.txt")) abort("Cannot journal wall. No request sent.");
    print("Excavating " + xy + " with " + picks + " pick(s).");
    string response = visit_url("choice.php?pwd&whichchoice=1650&option=1", true);
    if (!cli_execute("refresh inventory") || !cli_execute("refresh status")) abort("Failed to verify dig. No retry.");
    if (item_amount(to_item(12463)) <= shards) {
        close_wall();
        print("No shard at " + xy + ". Picks " + picks + " -> " + item_amount(to_item(12415)) +
            ". Wall excluded. Server: " + excerpt(response), "orange");
        mine_guard(run);
        if (item_amount(to_item(12415)) != picks || my_meat() != meat)
            abort("Resources changed without a shard. Check inventory before continuing.");
        if (find(create_matcher("(?i)already (?:dug|open|excavated|broke through)|no (?:longer a |more )?wall|guard tower", mine_text(response))))
            return false;
        print("Unverified dig. Stopping. Use mine run 0 0 1 to try a different wall with an owned pick.", "orange");
        return true;
    }
    run.digs += 1;
    print("Dig " + run.digs + " at " + xy + ": +" + (item_amount(to_item(12463)) - shards) + " shards, " +
        item_amount(to_item(12415)) + " picks remaining.");
    int delta = item_amount(to_item(12415)) - picks;
    // Rare: bonus picks, a big Helletite haul, or a named rare item.
    run.windfall = delta == 10 || delta == 110;
    run.rare = delta == 10 || delta == 110 || item_amount(to_item(12463)) - shards >= 66;
    foreach it, n in get_inventory() if (n > before_dig[it] && it != to_item(12463)) {
        print("Mining extra: " + it + " +" + (n - before_dig[it]), "green");
        if (find(create_matcher("(?i)proclamation|grimoire|crown|scepter|jigsaw", to_string(it)))) run.rare = true;
    }
    if (my_meat() > meat) print("Mining extra: +" + (my_meat() - meat) + " Meat", "green");
    if (run.rare) print("Rare outcome at " + xy + ".", "green");
    if (my_meat() < meat || (delta != -1 && delta != 10 && delta != 110)) abort("Unexpected dig cost or yield.");
    close_wall();
    mine_guard(run);
    return run.digs >= run.limit;
}

// Neighbours of a dug wall: orthogonal first, then diagonal.
int [int] wall_neighbours(int id) {
    int [int] out;
    int x = id % 1333 - 666;
    int y = id / 1333 - 666;
    int [int] dx = {0:0, 1:0, 2:1, 3:-1, 4:1, 5:-1, 6:1, 7:-1};
    int [int] dy = {0:1, 1:-1, 2:0, 3:0, 4:1, 5:1, 6:-1, 7:-1};
    for k from 0 to 7 {
        int nx = x + dx[k];
        int ny = y + dy[k];
        if (nx < -666 || nx > 666 || ny < -666 || ny > 666) continue;
        out[count(out)] = (ny + 666) * 1333 + nx + 666;
    }
    return out;
}

// Opt-in: after a rare dig, try its unopened neighbours (and theirs, while rares continue).
// Every follow-up is journaled in clusters.txt so outcomes can be compared later.
boolean dig_cluster(mining_run run, int origin, boolean [int] walls, boolean [int] opened, boolean [string] tried) {
    string file = prefix() + "clusters.txt";
    string [int] log;
    file_to_map(file, log);
    int [int] queue;
    int [int] source;
    foreach k, n in wall_neighbours(origin) { queue[count(queue)] = n; source[n] = origin; }
    int head = 0;
    while (head < count(queue)) {
        int id = queue[head];
        head += 1;
        string xy = map_xy(id);
        if (!walls[id] || opened[id] || tried[xy]) continue;
        print("Cluster follow-up at " + xy + " after rare at " + map_xy(source[id]) + ".");
        int completed = run.digs;
        run.rare = false;
        boolean stop = dig_wall(run, xy, tried);
        string result = run.digs > completed ? (run.rare ? "rare" : "common") : "stale";
        log[count(log)] = today_to_string() + " origin=" + map_xy(source[id]) + " wall=" + xy + " " + result;
        if (!map_to_file(log, file)) print("Could not save cluster log.", "orange");
        if (stop || (run.gentle && run.windfall)) return true;
        if (run.rare) foreach k, n in wall_neighbours(id) if (!(source contains n)) { queue[count(queue)] = n; source[n] = id; }
    }
    return false;
}

void mine_run(string command) {
    matcher cap = create_matcher("^mine cap ([0-9]|10)$", command);
    if (find(cap)) {
        set_property("doomboDailyPickCap", group(cap, 1));
        print("Daily paid pick cap: " + daily_pick_cap() + ". No purchases or digs.");
        return;
    }
    if (command == "mine proclaimed" || starts_with(command, "mine proclaimed ")) {
        string list = replace_string(substring(command, 15), ",", " ");
        if (!find(create_matcher("^(?: *(?:hot|cold|stench|spooky|sleaze|none))* *$", list))) {
            print("doombo mine proclaimed hot cold ... or doombo mine proclaimed none");
            return;
        }
        if (find(create_matcher("[a-z]", list))) set_property("doomboProclaimed", contains_text(list, "none") ? "" : replace_all(create_matcher("^ +| +$", list), ""));
        print("Proclamations marked as already had: " + (get_property("doomboProclaimed") == "" ? "none" : get_property("doomboProclaimed")) + ". Owned ones are found automatically.");
        return;
    }
    matcher args = create_matcher("^mine run ([0-9]{1,9}) ([0-9]{1,9}) ([1-9][0-9]{0,5})(?: (jelly|toast))?(?: (default|hot|cold|stench|spooky|sleaze))?(?: (adjacent))?$", command);
    if (!find(args)) {
        print("doombo mine run MAX_PICK_PRICE TOTAL_MEAT MAX_DIGS [jelly|toast] [REGION] [adjacent] (whole numbers, no commas). Use 0 0 for owned picks only.");
        return;
    }
    mining_run run;
    run.ceiling = to_int(group(args, 1));
    run.budget = to_int(group(args, 2));
    run.limit = to_int(group(args, 3));
    run.daily = picks_today();
    run.cap = daily_pick_cap();
    run.organ = group(args, 4);
    run.start_turns = my_adventures();
    run.leg = today_to_string() + "/" + my_ascensions();
    mine_guard(run);
    if (!cli_execute("refresh inventory")) abort("Cannot verify pickaxe inventory.");
    string [int] manifest;
    file_to_map(prefix() + "current.txt", manifest);
    string [int] meta = split_string(manifest[0], ",");
    if (count(meta) != 4 || to_int(meta[2]) <= 0) abort("Run doombo map before mining.");
    item original = equipped_item($slot[pants]);
    room [int] rooms;
    boolean [string] tried = tried_walls();
    boolean [int] opened;
    file_to_map(prefix() + "opened.txt", opened);
    string region = group(args, 5);
    boolean adjacent = group(args, 6) == "adjacent";
    int [string] biomes;
    boolean [int] walls;
    if (region != "" || adjacent) {
        for part from 0 to (to_int(meta[2]) - 1) / 5000 {
            clear(rooms);
            if (!file_to_map(prefix() + meta[0] + "_" + part + ".txt", rooms)) abort("Incomplete map.");
            foreach id, r in rooms {
                if (r.state == "fight") biomes["Next to " + r.zone] = r.element_id;
                if (adjacent && r.state == "dig") walls[id] = true;
            }
        }
    }
    if (adjacent) print("Adjacent mode: after a rare outcome, dig the neighbouring saved walls first. Clustering is unconfirmed.");
    if (region != "") {
        print("Targeting walls adjacent to " + region + " rooms. The revealed biome can differ.");
    }
    int stale = 0;
    try {
        for part from 0 to (to_int(meta[2]) - 1) / 5000 {
            clear(rooms);
            if (!file_to_map(prefix() + meta[0] + "_" + part + ".txt", rooms)) abort("Incomplete map.");
            foreach id, r in rooms {
                if (r.state != "dig" || id < 0 || id >= 1333 * 1333) continue;
                if (opened[id] || tried[map_xy(id)] || (region != "" && regions[biomes[r.zone]] != region)) continue;
                if (item_amount(to_item(12415)) == 0 && (run.daily >= daily_pick_cap() || run.ceiling == 0 || run.spent >= run.budget)) {
                    print("No picks remaining within the configured limits.");
                    return;
                }
                int completed = run.digs;
                run.rare = false;
                if (dig_wall(run, map_xy(id), tried)) return;
                stale = run.digs == completed ? stale + 1 : 0;
                if (stale >= 8) abort("Too many stale walls. Refresh the map.");
                if (adjacent && run.rare && run.digs > completed && dig_cluster(run, id, walls, opened, tried)) return;
            }
        }
        print("No further saved walls. Refresh the map.");
    } finally {
        if (equipped_item($slot[pants]) != original && !equip($slot[pants], original))
            print("Restore pants manually: " + original, "red");
        print("Mining: " + run.digs + " confirmed digs, " + run.purchased + " picks bought, " + run.spent +
            " Meat charged. Holding " + item_amount(to_item(12463)) + " shards. No donations.");
    }
}


int map_distance_squared(int id) {
    int x = id % 1333 - 666;
    int y = id / 1333 - 666;
    return x * x + y * y;
}

// Combat gem drop chance rises with distance from the centre (about 26% near it,
// 48-100% far out), so among equally bold rooms prefer the farther one. A
// Restaurant zone only breaks an exact distance tie.
boolean farther_room(int id, string zone, int other, string other_zone) {
    int d = map_distance_squared(id);
    int od = map_distance_squared(other);
    if (d != od) return d > od;
    return ends_with(zone, "Restaurant") && !ends_with(other_zone, "Restaurant");
}

void gem_report(string command, string [int] meta) {
    string [int] names = {1:"Default", 2:"Hot", 3:"Cold", 4:"Stench", 5:"Spooky", 6:"Sleaze"};
    int [int] bold;
    int [int] fallback;
    int [int] pile;
    int [int] tub;
    int [int] targets;
    int [int] piles;
    string [int] bold_zone;
    string [int] fallback_zone;
    room [int] rooms;
    for part from 0 to (to_int(meta[2]) - 1) / 5000 {
        clear(rooms);
        if (!file_to_map(prefix() + meta[0] + "_" + part + ".txt", rooms)) abort("Incomplete map.");
        foreach id, r in rooms {
            if (r.state != "fight") continue;
            int region = r.element_id;
            int matches = bold_count(r.code);
            if (matches == 2 && (!(fallback contains region) || farther_room(id, r.zone, fallback[region], fallback_zone[region]))) {
                fallback[region] = id;
                fallback_zone[region] = r.zone;
            }
            if (matches == 3) {
                targets[region] += 1;
                if (!(bold contains region) || farther_room(id, r.zone, bold[region], bold_zone[region])) {
                    bold[region] = id;
                    bold_zone[region] = r.zone;
                }
                if (command == "bolds") print(names[region] + " " + map_xy(id) + " " + r.code + " " + r.zone);
            }
            if (r.poi == "Pile of " + names[region] + " Gems") {
                piles[region] += 1;
                if (!(pile contains region) || map_distance_squared(id) > map_distance_squared(pile[region])) pile[region] = id;
            }
            if (r.poi == names[region] + " Tub" && (!(tub contains region) ||
                map_distance_squared(id) > map_distance_squared(tub[region]))) tub[region] = id;
        }
    }
    if (command == "bolds") return;
    foreach i, label in names {
        if (command != "gems" && command != "gems " + to_lower_case(label)) continue;
        string msg = label + ": " + targets[i] + " all-bold rooms";
        if (bold contains i) msg += ", try " + map_xy(bold[i]);
        else if (fallback contains i) msg += ", two-letter option " + map_xy(fallback[i]);
        if (i != 1) {
            string mod = label + " Resistance";
            msg += ". " + mod + " " + numeric_modifier(mod);
            if (command != "gems" && maximize(to_lower_case(label) + " res, -tie", true))
                msg += ", simulated " + numeric_modifier("Generated:_spec", mod);
            msg += ". Piles " + piles[i];
            if (pile contains i) msg += ", farthest " + map_xy(pile[i]);
            if (tub contains i) msg += ", farthest tub " + map_xy(tub[i]);
        }
        print(msg);
    }
    print("Saved locations only. Use gems inspect X,Y for individual requirements. Use doombo gems hot (or another element) to simulate gear.");
}

// Shared observations from the PileRes sheet, not a distance formula.
int pile_requirement(string xy) {
    int [string] req = {"78,-4":6, "93,21":6, "87,-2":6, "573,541":51, "224,55":12, "231,65":12, "44,-7":4, "46,-8":4, "56,77":8, "86,-2":6, "82,15":6, "60,72":9, "57,81":8, "53,74":9, "378,647":51};
    return req[xy];
}

// Familiars worth trying for resistance. Looked up by name because older KoLmafia
// versions don't know the Souls, and an unknown name would fail the maximizer.
string [int] res_familiars = split_string("Exotic Parrot,Gross Prophet,Flame-Broiled Soul,Flash-Frozen Soul,Bile-Drowned Soul,Oblivion-Haunted Soul,Lard-Bound Soul", ",");

familiar res_familiar(string name) {
    familiar f = to_familiar(name);
    return to_lower_case(to_string(f)) == to_lower_case(name) ? f : $familiar[none];
}

// Maximizer options for one element. It picks the strongest, so only offer owned
// familiars whose resistance KoLmafia can calculate.
string res_switches(string mod) {
    string spec;
    foreach i, name in res_familiars {
        familiar f = res_familiar(name);
        if (f == $familiar[none] || !have_familiar(f)) continue;
        if (f == $familiar[Exotic Parrot] || numeric_modifier(f, mod, 100, $item[none]) > 0) spec += ", switch " + f;
    }
    return spec;
}

boolean familiars_noted;
void note_unknown_familiars() {
    if (familiars_noted) return;
    familiars_noted = true;
    foreach i, name in res_familiars {
        familiar f = res_familiar(name);
        if (f == $familiar[none] || !have_familiar(f)) continue;
        float total = 0;
        foreach el in $strings[Hot,Cold,Stench,Spooky,Sleaze] total += numeric_modifier(f, el + " Resistance", 100, $item[none]);
        if (total <= 0) print("Not using " + f + ": this KoLmafia version doesn't know its resistances yet.", "orange");
    }
}

boolean res_familiar_out() {
    foreach i, name in res_familiars
        if (my_familiar() != $familiar[none] && my_familiar() == res_familiar(name)) return true;
    return false;
}

void pile_hint(int id, string el, string html) {
    string mod = el + " Resistance";
    matcher gate = create_matcher("(?i)requires +([0-9]+) +" + mod + "\\b", mine_text(html));
    boolean live = find(gate);
    int req = live ? to_int(group(gate,1)) : pile_requirement(map_xy(id));
    int [int] known;
    file_to_map(prefix()+"requirements.txt",known);
    if (live) {
        known[id]=req;
        if (!map_to_file(known,prefix()+"requirements.txt")) print("Could not cache requirement.","orange");
    } else if (known[id]>0) req=known[id];
    int current = to_int(numeric_modifier(mod));
    print("Current " + mod + " " + current);
    if (req == 0) { print("No known requirement. Check the live prompt."); return; }
    print((live ? "Live" : (known[id]>0 ? "Cached" : "Sheet only")) + " requirement " + req + ". Gap " + max(0,req-current) + ".");
    print("Estimated yield " + (2*req) + " gems based on twice the requirement.");
    if (current >= req || handling_choice() || current_round() != 0) return;
    string spec = to_lower_case(el) + " res, -tie" + res_switches(mod);
    if (!maximize(spec,true)) return;
    int projected = to_int(numeric_modifier("Generated:_spec",mod));
    print("Simulated gear and familiar " + projected + ". Remaining gap " + max(0,req-projected) + ".");
    if (projected >= req) return;
    foreach s in $skills[Astral Shell,Elemental Saucesphere,Scarysauce] {
        effect buff = to_effect(s);
        int bonus = to_int(numeric_modifier(buff,mod));
        if (have_skill(s) && have_effect(buff) == 0 && bonus > 0)
            print(s + " +" + bonus + " for " + mp_cost(s) + " MP (not cast).");
    }
}

// Manual pickups from recent session logs. Records the gem count from the receipt.
void pile_history(string [int] journal) {
    foreach i, lines in session_logs(1) {
        matcher events = create_matcher("(?m)^crimbo26[.]php[?]action=poi&pos=(-?[0-9]+),(-?[0-9]+)|^Took choice 1652/1:|^Took choice (?!1652/1:)|^crimbo26[.]php[?]action=leave|^You acquire Hell [a-z]+ [(]([0-9]+)[)]",lines);
        int id = -1;
        int got = -1;
        while (find(events)) {
            string line = group(events,0);
            if (contains_text(line,"action=poi")) {
                id = (666+to_int(group(events,2)))*1333 + 666+to_int(group(events,1));
                got = -1;
                continue;
            }
            if (starts_with(line,"You acquire")) {
                if (got >= 0 && ends_with(journal[got]," session")) journal[got] += " " + group(events,3);
                got = -1;
                continue;
            }
            got = -1;
            if (id >= 0 && contains_text(line,"1652/1:") && (!(journal contains id) || ends_with(journal[id]," session"))) {
                journal[id] = today_to_string() + " session";
                got = id;
            }
            id = -1;
        }
    }
}

// Journal entries: "DATE EL REQ GEMS" (scripted), "DATE session [GEMS]" (manual), "pending LEG".
string pile_receipt(string entry) {
    string [int] f = split_string(entry," ");
    if (f[0] == "pending") return "pickup started but unconfirmed";
    string day = count(f) > 0 && length(f[0]) == 8 ? substring(f[0],0,4)+"-"+substring(f[0],4,6)+"-"+substring(f[0],6,8) : f[0];
    string gems = f[1] == "session" ? (count(f) > 2 ? f[2] : "") : (count(f) > 3 ? f[3] : "");
    return "collected " + day + (gems != "" ? ", +" + gems + " gems" : "");
}

void scout(string command, string [int] meta) {
    matcher pos = create_matcher("^(gems inspect|inspect) (-?[0-9]{1,3}), *(-?[0-9]{1,3})$", command);
    if (!find(pos)) abort("Usage: doombo inspect 573,541");
    int x = to_int(group(pos,2));
    int y = to_int(group(pos,3));
    if (x < -666 || x > 666 || y < -666 || y > 666) abort("Invalid Labyrinth coordinates.");
    int id = (y + 666) * 1333 + x + 666;
    room [int] rooms;
    for part from 0 to (to_int(meta[2]) - 1) / 5000 {
        clear(rooms);
        if (!file_to_map(prefix() + meta[0] + "_" + part + ".txt", rooms)) abort("Incomplete map.");
        if (!(rooms contains id)) continue;
        room r = rooms[id];
        if (r.state != "fight" || r.poi == "-") {
            string [int] journal;
            file_to_map(prefix()+"piles.txt",journal);
            pile_history(journal);
            if (journal contains id) print(map_xy(id) + " " + r.zone + ": pile " + pile_receipt(journal[id]) + ". Nothing to inspect.");
            else print(map_xy(id) + ": no point of interest in the saved map. Run doombo map if one has appeared.");
            return;
        }
        if (group(pos,1) == "gems inspect" && !starts_with(r.poi, "Pile of ")) abort("No saved gem pile here.");
        if (handling_choice() || current_round() != 0 || in_multi_fight() || choice_follows_fight()) abort("Finish the current encounter first.");
        print(map_xy(id) + " " + r.zone + " - " + r.poi);
        int before = my_adventures();
        string html = visit_url("crimbo26.php?action=poi&pos=" + map_xy(id) + "&page=1", false);
        print(excerpt(html));
        matcher field = create_matcher("(?i)name=['\"]?whichchoice['\"]?\\s+value=['\"]?([0-9]+)", html);
        if (find(field)) {
            print("Choice " + group(field,1));
            matcher button = create_matcher("(?i)type=['\"]?submit['\"]?[^>]*?value=['\"]([^'\"]+)", html);
            while (find(button)) print("Button: " + group(button,1));
            if (handling_choice() && last_choice() == to_int(group(field,1))) visit_url("crimbo26.php?action=leave", false);
        }
        matcher kind = create_matcher("^Pile of (Cold|Hot|Spooky|Stench|Sleaze) Gems$", r.poi);
        if (find(kind)) pile_hint(id, group(kind,1), html);
        print("No choice submitted. Adventures " + before + " -> " + my_adventures() + ". Active choice: " + handling_choice());
        return;
    }
    abort("Room missing from saved map.");
}

// No open encounter. Labyrinth POIs (piles, veins, mounds) also work while overdrunk.
boolean encounter_idle() {
    return current_round() == 0 && !handling_choice() && !in_multi_fight() && !choice_follows_fight()
        && have_effect($effect[Beaten Up]) == 0;
}

// Combat zones additionally need the character to be able to adventure.
boolean burn_idle() {
    return encounter_idle() && my_inebriety() <= inebriety_limit();
}

boolean track_drop(item it, string output) {
    int id = to_int(it);
    if (output == "all") return true;
    if (output == "gems") return id >= 12416 && id <= 12421;
    return (id >= 12415 && id <= 12451) || (id >= 12455 && id <= 12457) ||
        (id >= 12463 && id <= 12489) || (id >= 12494 && id <= 12528);
}

string drop_line(int [item] amounts) {
    string line = "";
    foreach it, n in amounts if (n > 0)
        line += (line == "" ? "" : ", ") + it + " +" + n;
    return line == "" ? "no matching drops" : line;
}

int [item] loot_snapshot(string output) {
    if (output == "all") return get_inventory();
    int [item] stock;
    for i from 12415 to (output == "gems" ? 12421 : 12528) {
        item it = to_item(i);
        if (it != $item[none] && track_drop(it, output)) stock[it] = item_amount(it);
    }
    return stock;
}

// Ascending moves gems to Hagnk's. They still count toward the goal.
int gems_owned(int el) {
    item gem = to_item(12415 + el);
    return item_amount(gem) + closet_amount(gem) + storage_amount(gem);
}

// Set by auto: stop collecting an element once this many gems are owned.
int [int] pile_targets;

// Community pile list by libraryaddict: id -> resistance and region. A hint only.
// Auto downloads it once per run. Our own measurements win, and the live prompt
// is still checked before every pickup.
string pile_list_url = "https://crimbo26.lib.co.nz/piles.json";
int [int] listed_req;
int [int] listed_el;
// Piles whose prompt failed this run. Not journaled.
boolean [int] pile_skip;

void clear_pile_list() {
    clear(listed_req);
    clear(listed_el);
    clear(pile_skip);
}

// KoLmafia sends other sites no cookies or account data. Failure only means scanning.
boolean load_pile_list() {
    clear_pile_list();
    string json = visit_url(pile_list_url, false);
    int total = 0;
    if (find(create_matcher('(?s)^\\s*[{]\\s*"piles"\\s*:\\s*\\[.*\\][^\\[\\]]*[}]\\s*$', json))) {
        matcher rows = create_matcher('[{]([^{}]*)[}]', json);
        while (find(rows)) {
            total += 1;
            string row = group(rows, 1);
            matcher x = create_matcher('"x"\\s*:\\s*(-?[0-9]{1,3})\\s*(?:,|$)', row);
            matcher y = create_matcher('"y"\\s*:\\s*(-?[0-9]{1,3})\\s*(?:,|$)', row);
            matcher req = create_matcher('"resist"\\s*:\\s*([1-9][0-9]?)\\s*(?:,|$)', row);
            matcher name = create_matcher('"element"\\s*:\\s*"(hot|cold|stench|spooky|sleaze)"', row);
            if (!find(x) || !find(y) || !find(req) || !find(name)) continue;
            int across = to_int(group(x, 1)) + 666;
            int down = to_int(group(y, 1)) + 666;
            if (across < 0 || across > 1332 || down < 0 || down > 1332) continue;
            int id = down * 1333 + across;
            listed_req[id] = to_int(group(req, 1));
            foreach el, region in regions if (region == group(name, 1)) listed_el[id] = el;
        }
    }
    if (count(listed_req) == 0) {
        print("Public pile list unavailable. Scanning for piles instead.", "orange");
        return false;
    }
    print("Public pile list: " + count(listed_req) + " piles" +
        (total > count(listed_req) ? ", " + (total - count(listed_req)) + " unusable rows ignored" : "") + ".");
    return true;
}

// Requirement from our own measurements, then the public list. 0 is unknown.
int pile_need(int id, int el, int [int] known) {
    if (known[id] > 0) return known[id];
    return listed_el[id] == el ? listed_req[id] : 0;
}

record pile_target {
    int id;
    int el;
    int req;
    int bound;
    boolean tried;
};

string pile_mod(int el) { return regions[el] + " Resistance"; }

string pile_spec(int el) {
    return regions[el] + " res, -tie" + res_switches(pile_mod(el));
}

int pile_res(int el) { return to_int(numeric_modifier(pile_mod(el))); }

int pile_projection(int el) {
    if (!maximize(pile_spec(el),true)) return pile_res(el);
    return max(pile_res(el),to_int(numeric_modifier("Generated:_spec",pile_mod(el))));
}

void pile_equip(int el) {
    if (!maximize(pile_spec(el),false)) abort("Cannot maximize " + pile_mod(el));
}

// Only these five Doombo potions are eligible, and only from inventory.
item pile_potion(int el) {
    int [int] ids = {2:12472,3:12470,4:12488,5:12484,6:12465};
    return to_item(ids[el]);
}

int pile_potion_bonus(int el) {
    item it=pile_potion(el);
    if (it==$item[none] || !it.usable || item_amount(it)<1) return 0;
    effect e=effect_modifier(it,"Effect");
    if (e==$effect[none] || have_effect(e)>0) return 0;
    return max(0,to_int(numeric_modifier(e,pile_mod(el))));
}

// Optional direct casts only. Never retrieve potions or use a daily skill.
int pile_buffs(int el, int need, boolean cast_now) {
    int mp = my_mp();
    int bonus = 0;
    foreach s in $skills[Elemental Saucesphere,Astral Shell,Scarysauce] {
        if (bonus >= need) break;
        effect e = to_effect(s);
        int n = to_int(numeric_modifier(e,pile_mod(el)));
        if (n <= 0 || !have_skill(s) || have_effect(e) > 0 || mp < mp_cost(s)) continue;
        mp -= mp_cost(s);
        if (cast_now && (!use_skill(1,s) || have_effect(e) == 0)) break;
        bonus += n;
    }
    return bonus;
}

void pile_guard(string leg, int adv, int meat) {
    string pref = get_property("choiceAdventure1652");
    if (!encounter_idle() || leg != leg_key() || my_adventures()!=adv || my_meat()!=meat ||
        (pref != "" && pref != "0")) abort("Pile run stopped. Check state, resources and choice 1652 automation.");
}

boolean pile_offer(string page, int el) {
    string [int] terms = {2:"hell rub",3:"hell sapphire",4:"hell emerald",5:"hell hematite",6:"hell amethyst"};
    string plain = to_lower_case(mine_text(page));
    if (!contains_text(plain,"pile of " + regions[el] + " gems") || !contains_text(plain,terms[el])) return false;
    matcher forms = create_matcher("(?is)<form\\b[^>]*>.*?</form>",page);
    while (find(forms)) {
        string form = group(forms,0);
        if (find(create_matcher("(?i)name=['\"]?whichchoice['\"]?\\s+value=['\"]?1652\\b",form)) &&
            find(create_matcher("(?i)name=['\"]?option['\"]?\\s+value=['\"]?1\\b",form)) &&
            find(create_matcher("(?i)Pick them Up *\\(1(?: Adventure)?\\)",form)) &&
            !find(create_matcher("(?i)disabled|<select|<textarea|name=['\"]?(?:quantity|whichitem|amount)",form))) return true;
    }
    return false;
}

void pile_leave() {
    if (handling_choice() && last_choice()==1652) visit_url("crimbo26.php?action=leave",false);
}

int pile_gate(string page, int el) {
    matcher gate = create_matcher("(?i)requires +([0-9]+) +" + pile_mod(el) + "\\b",mine_text(page));
    return find(gate) ? to_int(group(gate,1)) : 0;
}

// Include manual pickups and pre-journal experiments, but never count a GET alone.
int pile_score(pile_target p) {
    // A hidden requirement cannot exceed resistance at the lowest successful inspection.
    if (p.req > 0) return p.req * 2;
    return min(2*p.bound,round((map_distance_squared(p.id) ** 0.5)/10.0));
}

void lower_pile_res(string mode) {
    if (res_familiar_out() && !use_familiar($familiar[none]))
        abort("Cannot temporarily dismiss " + my_familiar() + ".");
    string spec="-tie, -familiar";
    foreach el,name in regions if (el>1 && (mode=="all" || mode==name)) spec+=", -1 "+name+" res";
    if (!maximize(spec,false)) abort("Could not minimize resistance.");
    foreach el,name in regions if (el>1 && (mode=="all" || mode==name))
        print("Scanning "+name+" at "+pile_res(el)+" resistance.");
}

void run_piles(string command,string [int] meta) {
    matcher args = create_matcher("^gems (preview|survey|run) (all|hot|cold|stench|spooky|sleaze)(?: ([1-9][0-9]{0,3}))?((?: (?:reserve [0-9]{1,5}|each [1-9][0-9]{0,3}|scan [1-9][0-9]{0,2}|min [0-9]{1,4}|buffs|potions))*)$",command);
    if (!find(args) || (group(args,1)=="run" && group(args,3)=="")) {
        print("doombo gems preview|survey ELEMENT|all [scan N] or gems run ELEMENT|all MAX_TURNS [reserve N] [each N] [scan N] [min GEMS] [buffs] [potions]");
        return;
    }
    boolean spend = group(args,1)=="run";
    string mode = group(args,2);
    int limit = to_int(group(args,3));
    int [string] opt;
    matcher flags = create_matcher(" (reserve|each|scan|min|buffs|potions)(?: ([0-9]+))?",group(args,4));
    while (find(flags)) {
        string key = group(flags,1);
        if (opt contains key) abort("Duplicate option " + key);
        opt[key] = key=="buffs" || key=="potions" ? 1 : to_int(group(flags,2));
    }
    int start = my_adventures();
    int meat = my_meat();
    string leg = leg_key();
    if (spend) {
        limit = min(limit,start-opt["reserve"]);
        if (limit<=0) { print("Already at adventure reserve."); return; }
        protect_rollover();
    }
    int each = opt["each"]>0 ? opt["each"] : limit;
    int scan = opt["scan"]>0 ? opt["scan"] : max(5,mode=="all" ? min(each,ceil(limit/5.0)) : each);
    pile_guard(leg,start,meat);
    string file = prefix()+"piles.txt";
    string [int] journal;
    file_to_map(file,journal);
    pile_history(journal);
    int [int] known;
    file_to_map(prefix()+"requirements.txt",known);
    int [int,int] ids;
    room [int] rooms;
    int seen = 0;
    for part from 0 to (to_int(meta[2])-1)/5000 {
        clear(rooms);
        if (!file_to_map(prefix()+meta[0]+"_"+part+".txt",rooms)) abort("Incomplete map.");
        seen += count(rooms);
        foreach id,r in rooms {
            int el = r.element_id;
            if (id<0 || id>=1333*1333 || el<2 || el>6 || r.state!="fight" ||
                (mode!="all" && mode!=regions[el]) || to_lower_case(r.poi)!="pile of "+regions[el]+" gems") continue;
            // Piles are once per player, ever. Any journal entry, old or pending, means done.
            if (journal contains id || pile_skip[id]) continue;
            if ((pile_targets contains el) && gems_owned(el) >= pile_targets[el]) continue;
            ids[el,count(ids[el])] = id;
        }
    }
    if (seen!=to_int(meta[2])) abort("Map size mismatch.");
    pile_target [int] targets;
    int [int] possible;
    int [int] done;
    boolean [int] consumed;
    boolean survey=group(args,1)=="survey";
    boolean lower=survey || spend;
    int [int] bounds;
    file_to_map(prefix()+"pile_bounds.txt",bounds);
    foreach el in ids {
        possible[el] = pile_projection(el)+(opt["buffs"]>0 ? pile_buffs(el,999,false) : 0);
        if (opt["potions"]>0) possible[el]+=pile_potion_bonus(el);
    }
    pile_guard(leg,start,meat);
    if (count(ids)==0) { print("No remaining pile locations in this map."); return; }
    note_unknown_familiars();
    boolean restored=true;
    // With the public list, only unlisted piles need scanning at low resistance.
    boolean listed = spend && count(listed_req)>0;
    if (listed) {
        lower=false;
        foreach el,idx,id in ids if (pile_need(id,el,known)==0) lower=true;
    }
    familiar saved_fam=my_familiar();
    item [slot] prior;
    if (lower) {
        foreach sl in $slots[hat,back,shirt,weapon,off-hand,pants,acc1,acc2,acc3,familiar] prior[sl]=equipped_item(sl);
        if (!cli_execute("checkpoint")) abort("Cannot checkpoint survey gear.");
    }
    try {
        if (lower) lower_pile_res(mode);
        foreach el in ids {
            sort ids[el] by -map_distance_squared(value);
            // Give cached high-value candidates priority over closer unknowns.
            sort ids[el] by -(known[value]>0 ? 2*known[value] : round((map_distance_squared(value) ** 0.5)/10.0));
            if (survey) sort ids[el] by (known[value]>0 ? 2 : bounds[value]>0 ? 1 : 0);
            int best = -1;
            int checked = 0;
            foreach idx,id in ids[el] {
                if (listed && pile_need(id,el,known)>0) {
                    int need=pile_need(id,el,known);
                    if (need>possible[el] || need*2<opt["min"]) continue;
                    pile_target hint;
                    hint.id=id; hint.el=el; hint.req=need;
                    int slot_no=count(targets);
                    targets[slot_no]=hint;
                    if (best<0 || pile_score(hint)>pile_score(targets[best])) best=slot_no;
                    continue;
                }
                if (checked>=scan && !survey) { if (listed) continue; break; }
                if (survey && (known[id]>0 || checked>=scan)) {
                    if (known[id]>0) print("Cached "+regions[el]+" "+map_xy(id)+" requires "+known[id]+", estimate "+(2*known[id]));
                    if (known[id]<=0 || known[id]>possible[el] || known[id]*2<opt["min"]) continue;
                    pile_target cached;
                    cached.id=id; cached.el=el; cached.req=known[id];
                    int next=count(targets);
                    targets[next]=cached;
                    if (best<0 || pile_score(cached)>pile_score(targets[best])) best=next;
                    continue;
                }
                if (!survey && known[id]>0 && (known[id]>possible[el] || known[id]*2<opt["min"])) continue;
                pile_guard(leg,start,meat);
                string page = visit_url("crimbo26.php?action=poi&pos="+map_xy(id)+"&page=1",false);
                checked += 1;
                int req = pile_gate(page,el);
                boolean ready = pile_offer(page,el);
                pile_leave();
                pile_guard(leg,start,meat);
                if (page=="") abort("Empty pile response. Stopping.");
                if (req>0) {
                    known[id]=req;
                    remove bounds[id];
                    if (survey) print("Measured "+regions[el]+" "+map_xy(id)+" requires "+req+", estimate "+(req*2));
                } else if (ready && known[id]==0) {
                    if (!(bounds contains id) || pile_res(el)<bounds[id]) bounds[id]=pile_res(el);
                    if (survey) print("Hidden "+regions[el]+" "+map_xy(id)+" requires at most "+bounds[id]+".");
                }
                if (!ready && req==0) {
                    print("No verified pile at "+map_xy(id)+". Skipping.","orange");
                    continue;
                }
                if (req==0) req = known[id]>0 ? known[id] : pile_requirement(map_xy(id));
                if (req>possible[el] || (opt["min"]>0 && (req==0 || req*2<opt["min"]))) continue;
                pile_target p;
                p.id=id; p.el=el; p.req=req; p.bound=bounds[id];
                int pos=count(targets);
                targets[pos]=p;
                if (best<0 || pile_score(p)>pile_score(targets[best])) best=pos;
            }
            string report = regions[el]+" at "+pile_res(el)+" resistance checked "+checked+"/"+count(ids[el])+", projected resistance "+possible[el];
            if (best<0) print(report+". No eligible pile in scan. Resistance item: "+pile_potion(el)+" ("+item_amount(pile_potion(el))+" owned).");
            else {
                pile_target p=targets[best];
                print(report+". Best "+map_xy(p.id)+(p.req>0 ? " requires "+p.req+", estimated "+(p.req*2)+" gems." : " already eligible, yield unknown."));
            }
        }
    } finally {
        if (lower) {
            pile_leave();
            if (my_familiar()!=saved_fam && !use_familiar(saved_fam)) restored=false;
            if (!cli_execute("outfit checkpoint")) restored=false;
            foreach sl,it in prior if (equipped_item(sl)!=it) {
                print("Check "+sl+" expected "+it+", found "+equipped_item(sl),"red");
                restored=false;
            }
        }
    }
    if (count(bounds)>0 && !map_to_file(bounds,prefix()+"pile_bounds.txt")) abort("Cannot save pile bounds.");
    if (count(known)>0 && !map_to_file(known,prefix()+"requirements.txt")) abort("Cannot save pile requirements.");
    if (!restored) abort("Check survey outfit before continuing. No pickups submitted.");
    pile_guard(leg,start,meat);
    if (survey) {
        sort targets by -pile_score(value);
        int shown=0;
        foreach idx,p in targets {
            if (p.req<=0 || shown>=10) continue;
            shown+=1;
            print("#"+shown+" "+regions[p.el]+" "+map_xy(p.id)+" requires "+p.req+", estimated "+(p.req*2));
        }
        print("Survey complete. Outfit restored. No pickups. Adventures "+start+" -> "+my_adventures());
        return;
    }
    if (!spend) { print("Preview only. No pickups, gear changes or casts."); return; }
    if (count(targets)==0) { print(listed ? "No targets left in reach at this size." : "No targets. Run doombo map or widen the scan."); return; }
    familiar original = my_familiar();
    int total=0;
    int [item] gains;
    pile_guard(leg,start,meat);
    if (!cli_execute("checkpoint")) abort("Cannot save outfit.");
    try {
        while (total<limit) {
            int best=-1;
            foreach idx,p in targets {
                if (p.tried || done[p.el]>=each) continue;
                if ((pile_targets contains p.el) && gems_owned(p.el) >= pile_targets[p.el]) continue;
                if (best<0 || pile_score(p)>pile_score(targets[best]) ||
                    (pile_score(p)==pile_score(targets[best]) && done[p.el]<done[targets[best].el])) best=idx;
            }
            if (best<0) break;
            pile_target p=targets[best];
            targets[best].tried=true;
            int el=p.el;
            string xy=map_xy(p.id);
            protect_rollover();
            pile_guard(leg,start-total,meat);
            if (my_adventures()<=opt["reserve"]) break;
            pile_equip(el);
            pile_guard(leg,start-total,meat);
            int reach = pile_res(el) + (opt["buffs"]>0 ? pile_buffs(el,999,false) : 0);
            if (p.req>reach && opt["potions"]>0 && !consumed[el] && reach+pile_potion_bonus(el)>=p.req) {
                consumed[el]=true;
                if (!use(1,pile_potion(el))) abort("Resistance potion failed.");
            }
            if (p.req>pile_res(el) && opt["buffs"]>0 && p.req<=pile_res(el)+pile_buffs(el,999,false))
                pile_buffs(el,p.req-pile_res(el),true);
            pile_guard(leg,start-total,meat);
            if (p.req>pile_res(el)) { print("Skipping "+xy+" below requirement."); continue; }
            int before=my_adventures();
            item gem=to_item(12415+el);
            int stock=item_amount(gem);
            if (gem==$item[none]) abort("Unknown gem item.");
            string page=visit_url("crimbo26.php?action=poi&pos="+xy+"&page=1",false);
            if (!pile_offer(page,el) || !handling_choice() || last_choice()!=1652) {
                pile_leave();
                pile_guard(leg,before,meat);
                int gate=pile_gate(page,el);
                if (gate>pile_res(el)) {
                    known[p.id]=gate;
                    if (!map_to_file(known,prefix()+"requirements.txt")) abort("Cannot save pile requirements.");
                    print("Skipped "+xy+". It needs "+gate+" resistance, not "+p.req+".","orange");
                    continue;
                }
                pile_skip[p.id]=true;
                print("Skipped "+xy+". Unverified pickup prompt. "+excerpt(page),"orange");
                continue;
            }
            protect_rollover();
            if (leg!=leg_key() || current_round()!=0 || before!=my_adventures() || my_meat()!=meat ||
                before<=opt["reserve"] || pile_res(el)<p.req || item_amount(gem)!=stock)
                abort("State changed. No pickup submitted.");
            journal[p.id]="pending "+leg;
            if (!map_to_file(journal,file)) abort("Could not journal pickup.");
            string receipt=visit_url("choice.php?pwd&whichchoice=1652&option=1",true);
            if (!cli_execute("refresh status")) abort("Cannot verify pickup. No retry.");
            int delta=item_amount(gem)-stock;
            if (delta<=0 || before-my_adventures()!=1 || !encounter_idle() || leg!=leg_key() || my_meat()!=meat)
                abort("Unverified pickup at "+xy+". No retry. "+excerpt(receipt));
            done[el]+=1;
            total+=1;
            gains[gem]+=delta;
            journal[p.id]=today_to_string()+" "+el+" "+p.req+" "+delta;
            if (!map_to_file(journal,file)) abort("Pickup confirmed but receipt save failed.");
            print(xy+" +"+delta+" "+gem+". Adventures left "+my_adventures());
            if (p.req>0 && delta!=2*p.req) print("Yield differs from twice the requirement.","orange");
        }
    } finally {
        pile_leave();
        if (my_familiar()!=original && !use_familiar(original)) print("Restore familiar manually: "+original,"red");
        if (!cli_execute("outfit checkpoint")) print("Check outfit restoration.","red");
        print("Piles: "+total+" confirmed, adventures "+start+" -> "+my_adventures()+". "+drop_line(gains));
    }
}

// Only allow one-turn options whose choice and button were recorded in the session.
boolean harvest_form(string html, int choice, string label) {
    matcher forms = create_matcher("(?is)<form\\b[^>]*>.*?</form>", html);
    while (find(forms)) {
        string form = group(forms,0);
        if (find(create_matcher("(?i)name=['\"]?whichchoice['\"]?\\s+value=['\"]?" + choice + "\\b", form)) &&
            find(create_matcher("(?i)name=['\"]?option['\"]?\\s+value=['\"]?1\\b", form)) &&
            contains_text(form, label + " (1 Adventure)") &&
            !find(create_matcher("(?i)<select|<textarea|name=['\"]?(?:whichitem|quantity|amount)", form))) return true;
    }
    return false;
}

// How the last farm run ended: limit, empty, stale or unverified.
string harvest_state;
int harvest_stale_limit = 4;
// Rooms that offered nothing this run. Skipped, not journaled.
boolean [int] harvest_skip;

void harvest(string command, string [int] meta) {
    harvest_state = "";
    matcher args = create_matcher("^farm (veins|meat) ([0-9]{1,5}) ([1-9][0-9]{0,4})(?: (default|cold|hot|spooky|stench|sleaze))?$", command);
    if (!find(args)) {
        print("doombo farm veins|meat RESERVE MAX_VISITS [REGION]");
        return;
    }
    boolean vein = group(args,1) == "veins";
    string poi = vein ? "Gem Vein" : "Meat Mound";
    string label = vein ? "Mine the Vein" : "Carve Some Out";
    int choice = vein ? 1647 : 1646;
    int reserve = to_int(group(args,2));
    int limit = to_int(group(args,3));
    string region = group(args,4);
    int start = my_adventures();
    string leg = leg_key();
    string file = prefix() + "harvest.txt";
    string [int] visited;
    file_to_map(file, visited);
    int done = 0;
    int stale = 0;
    int gained = 0;
    room [int] rooms;
    try {
        for part from 0 to (to_int(meta[2]) - 1) / 5000 {
            clear(rooms);
            if (!file_to_map(prefix() + meta[0] + "_" + part + ".txt", rooms)) abort("Incomplete map.");
            foreach id, r in rooms {
                if (done >= limit || my_adventures() <= reserve) { harvest_state = "limit"; return; }
                if (id < 0 || id >= 1333 * 1333 || r.state != "fight" || r.poi != poi || !(regions contains r.element_id)) continue;
                if (region != "" && region != regions[r.element_id]) continue;
                // Veins and mounds are once per player, ever. Skip any earlier attempt.
                if ((visited contains id) || (harvest_skip contains id)) continue;
                protect_rollover();
                string pref = get_property("choiceAdventure" + choice);
                if (!encounter_idle() || leg != leg_key() || (pref != "" && pref != "0")) abort("Check current encounter or choice automation.");
                int before = my_adventures();
                int meat = my_meat();
                int [item] old = loot_snapshot("gems");
                string xy = map_xy(id);
                string page = visit_url("crimbo26.php?action=poi&pos=" + xy + "&page=1", false);
                if (before != my_adventures() || my_meat() != meat || current_round() != 0 ||
                    (handling_choice() && last_choice() != choice) || leg != leg_key()) abort("Unexpected state at " + xy);
                if (!harvest_form(page, choice, label)) {
                    if (handling_choice()) visit_url("crimbo26.php?action=leave", false);
                    print("Skipped " + xy + " " + excerpt(page), "orange");
                    harvest_skip[id] = true;
                    if (++stale >= harvest_stale_limit || !encounter_idle() || page == "") { harvest_state = "stale"; return; }
                    continue;
                }
                visited[id] = leg;
                if (!map_to_file(visited, file)) abort("Cannot save harvest attempt.");
                string response = visit_url("choice.php?pwd&whichchoice=" + choice + "&option=1", true);
                if (!cli_execute("refresh status")) abort("Unverified visit. No retry.");
                int delta = my_meat() - meat;
                string result = delta + " Meat";
                if (vein) {
                    if (delta < 0) abort("Unexpected Meat cost.");
                    delta = 0;
                    int [item] now = loot_snapshot("gems");
                    int [item] rewards;
                    foreach it, n in now if (n > old[it]) {
                        rewards[it] = n - old[it];
                        delta += rewards[it];
                    }
                    result = drop_line(rewards);
                }
                if (!encounter_idle() || leg_key() != leg || my_adventures() != before - 1 || delta <= 0) {
                    print("Unverified result at " + xy + ". No retry. " + excerpt(response), "orange");
                    harvest_state = "unverified";
                    return;
                }
                done += 1;
                gained += delta;
                stale = 0;
                print(poi + " " + xy + " " + result);
            }
        }
        harvest_state = done >= limit || my_adventures() <= reserve ? "limit" : "empty";
        if (harvest_state == "empty") print("No more saved targets. Run doombo map for new ones.");
    } finally {
        print(done + " confirmed visits, +" + gained + (vein ? " gems" : " Meat") + ". Adventures " + start + " -> " + my_adventures());
    }
}

int gem_goal(int el) {
    string value = get_property("doomboGoal_" + regions[el]);
    return value == "" ? 11 : max(0, to_int(value));
}

int remaining(int el) {
    return max(0, gem_goal(el) - gems_owned(el));
}

// The four gem shop tiers of a region. KoLmafia may not know the newer items by name.
string shop_tiers(int el) {
    int first = 12422 + (el - 1) * 5;
    string line = "";
    foreach i, cost in int [int] {0:1, 1:10, 2:100, 3:1000} {
        item it = to_item(first + i);
        string label = it == $item[none] ? (i == 3 ? "Grimoire" : "item #" + (first + i)) : to_string(it);
        line += (line == "" ? "" : ", ") + label + " (" + to_string(cost, "%,d") + ")";
    }
    return line;
}

void plan(string command) {
    matcher goal = create_matcher("^goal (all|default|hot|cold|stench|spooky|sleaze) ([0-9]{1,7})$", command);
    if (starts_with(command, "goal")) {
        if (!find(goal)) { print("doombo goal REGION|all DESIRED_TOTAL"); return; }
        foreach el, name in regions if (group(goal,1) == "all" || group(goal,1) == name)
            set_property("doomboGoal_" + name, group(goal,2));
    }
    print("Ascension " + my_ascensions() + ", " + my_adventures() + " adventures. " +
        item_amount(to_item(12415)) + " picks, " + item_amount(to_item(12463)) + " shards held. No donations.");
    if (date_protected()) print("Rollover protected. Turn spending disabled.", "orange");
    if (!encounter_idle()) print("Finish your encounter or check character state before farming.", "orange");
    else if (!burn_idle()) print("Overdrunk: combat burns are off. Piles, veins and mounds still work.", "orange");
    claim_status();
    int need = 0;
    foreach el, name in regions {
        item gem = to_item(12415 + el);
        int gap = remaining(el);
        string where = (closet_amount(gem) > 0 ? ", closet " + closet_amount(gem) : "") +
            (storage_amount(gem) > 0 ? ", storage " + storage_amount(gem) : "");
        print(name + " " + gem + ": " + gems_owned(el) + "/" + gem_goal(el) + ", short " + gap +
            (where == "" ? "" : " (inventory " + item_amount(gem) + where + ")") + ". Shop: " + shop_tiers(el) + ".");
        if (gap > 0 && (need == 0 || gap > remaining(need))) need = el;
    }
    if (need > 0) print("Largest gap: " + regions[need] + ". Best first: doombo bonanza" +
        (need == 1 ? "" : ", doombo gems preview " + regions[need]) +
        ", doombo farm veins 100 5 " + regions[need] + ", then doombo burn 100 goals 10 doombo.");
    else print("All gem goals met.");
    print("Goals count inventory, closet and storage. No shop orders placed. Set with doombo goal REGION|all COUNT.");
}

void piles(string command, string [int] meta) {
    matcher args = create_matcher("^piles (hot|cold|stench|spooky|sleaze)(?: ([1-9][0-9]?))?$", command);
    if (!find(args)) { print("doombo piles ELEMENT [COUNT]"); return; }
    string el = group(args,1);
    int limit = group(args,2) == "" ? 10 : to_int(group(args,2));
    int [int] candidates;
    room [int] rooms;
    for part from 0 to (to_int(meta[2]) - 1) / 5000 {
        clear(rooms);
        if (!file_to_map(prefix() + meta[0] + "_" + part + ".txt", rooms)) abort("Incomplete map.");
        foreach id, r in rooms if (r.state == "fight" && to_lower_case(r.poi) == "pile of " + el + " gems")
            candidates[count(candidates)] = id;
    }
    sort candidates by -map_distance_squared(value);
    float res = numeric_modifier(el + " Resistance");
    float possible = res;
    if (maximize(el + " res, -tie", true)) possible = numeric_modifier("Generated:_spec", el + " Resistance");
    print(el + " resistance " + res + ", simulated " + possible + ". Farthest first. No gear changed.");
    foreach i, id in candidates {
        if (i >= limit) break;
        string xy = map_xy(id);
        int req = pile_requirement(xy);
        print("doombo gems inspect " + xy + " - " + (req == 0 ? "unknown requirement" :
            "reported " + req + (res >= req ? " ready" : (possible >= req ? " reachable with gear" : " needs buffs"))));
    }
}

void session_report(int days) {
    int digs = 0;
    int submits = 0;
    int burned = 0;
    int charges = 0;
    int turns = 0;
    foreach i, logtext in session_logs(days) {
        matcher actions = create_matcher("(?m)^Took choice 1650/1:", logtext);
        while (find(actions)) submits += 1;
        matcher receipts = create_matcher("(?m)^You acquire (?:an item: )?shard(?:s)? of Helletite\\b", logtext);
        while (find(receipts)) digs += 1;
        matcher burns = create_matcher("(?m)^> Burn: ([0-9]+) confirmed fights[.] Adventures ([0-9]+) -> ([0-9]+)", logtext);
        while (find(burns)) {
            burned += to_int(group(burns,1));
            turns += to_int(group(burns,2)) - to_int(group(burns,3));
        }
        matcher prices = create_matcher("(?m)^buy [0-9,]+ Crimbonium pickaxes? for [0-9,]+ each from Uncle P's Antiques\\RYou spent ([0-9,]+) Meat", logtext);
        while (find(prices)) charges += to_int(group(prices,1));
    }
    print("Logged burns: " + burned + " wins, net " + turns + " adventures spent.");
    print("Wall submissions: " + submits + ", shard receipts: " + digs + ". Includes manual actions.");
    print("Uncle P receipt total: " + charges + " Meat, excluding mall and supplies. Paid slots counted today: " +
        picks_today() + "/" + daily_pick_cap() + ".");
}

void zone_drops() {
    string [int] zones = {12464:"Abattoir", 12465:"Bordello", 12466:"Casino", 12467:"Dungeon", 12468:"Edifice", 12469:"Fortress", 12470:"Gazebo", 12471:"Henge", 12472:"Igloo", 12473:"Jail", 12474:"Kiosk", 12475:"Library", 12476:"Museum", 12477:"Nursery", 12478:"Orphanage", 12479:"Prison", 12480:"Quarry", 12481:"Restaurant", 12482:"Spire", 12483:"Theater", 12484:"Undercroft", 12485:"Vault", 12486:"Windmill", 12487:"Xylophone-Store", 12488:"Yurt", 12489:"Ziggurat"};
    foreach id, name in zones {
        item it = to_item(id);
        print(name + " - " + (it == $item[none] ? "item #" + id : it + " (" + item_amount(it) + " held)") +
            " - doombo burn 50 rotate 5 doombo zone " + to_lower_case(name));
    }
}

void help_doombo() {
    print("Auto: auto preview [RESERVE] shows the plan. auto RESERVE [max ADVENTURES] [nocombat] [nopicks] buys and digs up to 3 pickaxes a leg, then runs bonanza, piles, veins and diamond-room fights. auto minpile GEMS sets the smallest pile taken before diamond veins. auto veins GEM picks the vein gem (default: diamonds; goals stops at gem targets).");
    print("Flip: flip preview [PICKS] shows the plan. flip [PICKS] buys pickaxes from Uncle P's and lists them just under the cheapest other store, stopping when a pick would leave under 100,000 profit. flip keep N sets the picks never listed (default 1).");
    print("Map: map downloads new rooms, walls and points of interest. map full starts over. No adventures.");
    print("Piles: gems preview|survey ELEMENT|all [scan N] or gems run ELEMENT|all MAX_TURNS [reserve N] [each N] [scan N] [min GEMS] [buffs] [potions]");
    print("Reports: status, plan, log [2], drops, rares, scan, bolds, gems [ELEMENT], piles ELEMENT [COUNT], inspect X,Y");
    print("Set inventory targets: goal REGION|all COUNT. Regions: default hot cold stench spooky sleaze.");
    print("Burn: burn RESERVE REGION|rotate|balance|goals [MAX_FIGHTS] [quiet|all|doombo|gems] [zone NAME]");
    print("Save verbosity: burn output quiet|all|doombo|gems. Rotate uses 3/3 rooms. Goals stops at targets.");
    print("Mimic: mimic reports eggs and the bank; burn ... mimic lays eggs of demons the bank still needs; mimic donate donates them via c2t_megg.");
    print("Locket: locket shows registered demons. Burns wear an owned locket while a room has unregistered demons; burn RESERVE locket [MAX] routes to them.");
    print("Farm: farm veins|meat RESERVE MAX_VISITS [REGION]. Inspect other POIs first. Search by name with doombo NAME.");
    print("Bonanza: update, check, bonanza list. Only bonanza collects, and only Hell diamonds. bonanza any accepts any gem.");
    print("bonanza override: collect even if it ends A Date With Tomorrow.");
    print("Sea adapter: sea [rotate|balance|REGION] [OUTPUT] turns=N. Bare sea is a preview.");
    print("Mining: mine, mine cap 0-10, mine proclaimed ELEMENTS, mine run MAX_PICK_PRICE TOTAL_MEAT MAX_DIGS [jelly|toast] [REGION] [adjacent]");
}

// ---- Combat Lover's locket ----
// Room codes are three letters; each letter is one labyrinth demon. KoLmafia
// numbers them 2554 (a, Anti-Angel) to 2579 (z, Zippergut) in letter order.
string LETTERS = "abcdefghijklmnopqrstuvwxyz";
int demon_index(string letter) { return index_of(LETTERS, letter); }
monster demon(int i) { return to_monster(2554 + i); }
string demon_label(int i) { return to_upper_case(substring(LETTERS, i, i + 1)) + " " + demon(i); }

item locket_item() { return to_item(10893); }
boolean locket_worn() {
    foreach sl in $slots[acc1, acc2, acc3] if (equipped_item(sl) == locket_item()) return true;
    return false;
}
boolean locket_owned() { return item_amount(locket_item()) > 0 || locket_worn(); }

// Per-character journal, letter index -> "DATE stored|already|refused|mafia".
// Mafia only knows the locket after reading the reminisce page, so this never
// shrinks when get_locket_monsters() returns fewer.
string [int] locket_journal() {
    string file = prefix() + "locket.txt";
    string [int] journal;
    file_to_map(file, journal);
    boolean changed = false;
    foreach m in get_locket_monsters() {
        int i = to_int(m) - 2554;
        if (i >= 0 && i < 26 && !(journal contains i)) { journal[i] = today_to_string() + " mafia"; changed = true; }
    }
    if (changed && !map_to_file(journal, file)) print("Could not save locket journal.", "orange");
    return journal;
}

// Demons in this room code that still need registering (deduplicated).
boolean [int] locket_needed(string code, string [int] journal) {
    boolean [int] need;
    if (length(code) != 3) return need;
    for k from 0 to 2 {
        int i = demon_index(substring(to_lower_case(code), k, k + 1));
        if (i >= 0 && !(journal contains i)) need[i] = true;
    }
    return need;
}

// Read the end-of-combat text. Returns true when something was recorded.
boolean record_locket(string page, string [int] journal) {
    int i = to_int(last_monster()) - 2554;
    if (i < 0 || i > 25) return false;
    // Plural-named demons (Fleshpile, Headstack, Quisling Souls) get "your foes".
    string status = find(create_matcher("a photo of your foes? appears inside it", page)) ? "stored" :
        contains_text(page, "Light glints off of your locket") ? "already" :
        contains_text(page, "would be too painful") ? "refused" : "";
    if (status == "") {
        print("Locket: no locket message after " + demon_label(i) + ". Not recorded.", "orange");
        return false;
    }
    journal[i] = today_to_string() + " " + status;
    if (!map_to_file(journal, prefix() + "locket.txt")) abort("Locket result seen but journal save failed.");
    print("Locket " + status + ": " + demon_label(i));
    return true;
}

void locket_report(string [int] meta) {
    string [int] journal = locket_journal();
    int stored = 0;
    foreach i, v in journal if (!ends_with(v, " refused")) stored += 1;
    print("Combat Lover's locket: " + (locket_owned() ? "owned" : "not owned") + ". Registered " + stored + "/26 labyrinth demons (Doombo journal plus Mafia's list).");
    foreach i, v in journal if (ends_with(v, " refused")) print("Refused by the locket: " + demon_label(i));
    if (count(journal) >= 26) { print("All 26 accounted for. Burns leave the locket alone."); return; }
    int [int] near;
    string [int] where;
    room [int] rooms;
    for part from 0 to (to_int(meta[2]) - 1) / 5000 {
        clear(rooms);
        if (!file_to_map(prefix() + meta[0] + "_" + part + ".txt", rooms)) abort("Incomplete map.");
        foreach id, r in rooms {
            if (id < 0 || id >= 1333 * 1333 || r.state != "fight") continue;
            foreach i in locket_needed(r.code, journal)
                if (!(near contains i) || map_distance_squared(id) < map_distance_squared(near[i])) {
                    near[i] = id;
                    where[i] = r.zone + " (" + r.code + ")";
                }
        }
    }
    for i from 0 to 25 if (!(journal contains i))
        print("Missing " + demon_label(i) + ": " + ((near contains i) ? "nearest " + map_xy(near[i]) + " " + where[i] : "no saved room has this letter"));
    print("Report only. No turns spent. Fill with doombo burn RESERVE locket [MAX_FIGHTS].");
}

// ---- Chest Mimic eggs ----
// Laying an egg is a combat skill (7494): Chest Mimic active, 50 familiar
// experience, 11 eggs a day. Donations go through the third-party c2t_megg
// script (3 a day). The bank shows only which monsters are unlocked (100
// donations); c2t_megg saves that list to data/c2t_megg_maxlist.txt.
// LIVE-ONLY BEGIN
boolean mimic_owned() { return have_familiar($familiar[Chest Mimic]); }
int mimic_exp() { return $familiar[Chest Mimic].experience; }
familiar active_familiar() { return my_familiar(); }
boolean switch_familiar(familiar f) { return use_familiar(f) && my_familiar() == f; }
// LIVE-ONLY END

boolean labyrinth_demon(int id) { return id >= 2554 && id <= 2580; }
string mimic_label(int id) { return id == 2580 ? "1-Horned Demon" : demon_label(id - 2554); }

// mimicEggMonsters is "id:count,id:count" for the eggs held.
int [int] mimic_eggs_held() {
    int [int] held;
    foreach i, part in split_string(get_property("mimicEggMonsters"), ",") {
        matcher m = create_matcher("^\\s*([0-9]+):([0-9]+)\\s*$", part);
        if (find(m)) held[to_int(group(m, 1))] = to_int(group(m, 2));
    }
    return held;
}

boolean [int] mimic_unlocked() {
    boolean [int] out;
    foreach i, line in file_to_array("c2t_megg_maxlist.txt") if (to_int(line) > 0) out[to_int(line)] = true;
    return out;
}

// One egg per fight, only for labyrinth demons the bank still needs, and only
// while eggs held of that demon plus today's donations stay under 3.
boolean want_egg(int id, int [int] held, boolean [int] unlocked) {
    return labyrinth_demon(id) && !unlocked[id] && mimic_exp() >= 50 &&
        to_int(get_property("_mimicEggsObtained")) < 11 &&
        held[id] + to_int(get_property("_mimicEggsDonated")) < 3;
}

void mimic_report() {
    int [int] held = mimic_eggs_held();
    boolean [int] unlocked = mimic_unlocked();
    print("Chest Mimic: " + (mimic_owned() ? "owned, " + mimic_exp() + " experience (" + (mimic_exp() / 50) + " eggs' worth)" : "not owned") + ".");
    print("Today: " + to_int(get_property("_mimicEggsObtained")) + "/11 eggs made, " + to_int(get_property("_mimicEggsDonated")) + "/3 donated.");
    string eggs = "";
    foreach id, n in held if (labyrinth_demon(id) && n > 0) eggs += (eggs == "" ? "" : ", ") + mimic_label(id) + " x" + n + (unlocked[id] ? " (unlocked)" : "");
    print("Labyrinth eggs held: " + (eggs == "" ? "none" : eggs) + ".");
    int open = 0;
    string done = "";
    for id from 2554 to 2580 if (unlocked[id]) { open += 1; done += (done == "" ? "" : ", ") + mimic_label(id); }
    if (count(unlocked) == 0) print("No c2t_megg unlocked list. Run c2t_megg update (opens the bank, no donation).", "orange");
    else print("Unlocked at the bank: " + open + "/27 labyrinth demons" + (done == "" ? "" : ": " + done) + ". From c2t_megg's list of " + count(unlocked) + ".");
    print("Report only. Lay eggs with doombo burn RESERVE REGION [MAX] mimic; donate with doombo mimic donate.");
}

// Donate held labyrinth-demon eggs the bank still needs, through c2t_megg.
// Journal first, verify both counters after, never retry an unverified donation.
void mimic_donate() {
    if (!mimic_owned()) abort("No Chest Mimic.");
    string file = prefix() + "mimic.txt";
    string [int] log;
    file_to_map(file, log);
    boolean [int] pending;
    foreach i, entry in log {
        matcher p = create_matcher("^pending (" + today_to_string() + ") ([0-9]+)$", entry);
        if (find(p)) pending[to_int(group(p, 2))] = true;
    }
    int [int] held = mimic_eggs_held();
    boolean [int] unlocked = mimic_unlocked();
    int total = 0;
    foreach id, n in held {
        int donated = to_int(get_property("_mimicEggsDonated"));
        if (donated >= 3) break;
        if (!labyrinth_demon(id) || n <= 0) continue;
        if (unlocked[id]) { print("Skipping " + mimic_label(id) + ": already unlocked at the bank."); continue; }
        if (pending[id]) { print("Skipping " + mimic_label(id) + ": an unverified donation is pending today. Check the bank by hand.", "orange"); continue; }
        if (to_int(to_monster("[" + id + "]")) != id) {
            print("Skipping " + mimic_label(id) + ": KoLmafia doesn't know monster " + id + " yet, and c2t_megg would donate a random egg. Donate it by hand at the bank.", "orange");
            continue;
        }
        int key = count(log);
        log[key] = "pending " + today_to_string() + " " + id;
        if (!map_to_file(log, file)) abort("Cannot journal donation. Nothing sent.");
        if (!cli_execute("c2t_megg donate [" + id + "]")) abort("c2t_megg donate failed for " + mimic_label(id) + ". Is c2t_megg installed? No retry.");
        int gave = to_int(get_property("_mimicEggsDonated")) - donated;
        int [int] after = mimic_eggs_held();
        int dropped = n - after[id];
        if (gave <= 0 || gave != dropped) abort("Unverified donation of " + mimic_label(id) + " (donations +" + gave + ", eggs -" + dropped + "). No retry.");
        log[key] = today_to_string() + " " + id + " donated " + gave;
        if (!map_to_file(log, file)) abort("Donation confirmed but journal save failed.");
        total += gave;
        print("Donated " + gave + " " + mimic_label(id) + " egg" + (gave == 1 ? "" : "s") + ".");
    }
    print("Mimic donations: " + total + " this run, " + to_int(get_property("_mimicEggsDonated")) + "/3 today.");
}

void burn_turns(string command, string [int] meta) {
    matcher setting = create_matcher("^burn output (all|doombo|gems|quiet)$", command);
    if (find(setting)) {
        set_property("doomboBurnOutput", group(setting,1));
        print("Burn output saved: " + group(setting,1));
        return;
    }
    matcher args = create_matcher("^burn ([0-9]{1,5}) (cold|hot|spooky|stench|sleaze|default|rotate|balance|goals|locket)(?: ([1-9][0-9]{0,4}))?(?: (all|doombo|gems|quiet))?(?: zone ([a-z-]+))?(?: (mimic))?$", command);
    if (!find(args)) {
        print("doombo burn RESERVE REGION|rotate|balance|goals|locket [MAX_FIGHTS] [all|doombo|gems|quiet] [zone QUARRY] [mimic]");
        print("Example: doombo burn 50 cold 3 leaves at least 50 adventures and attempts up to 3 fights.");
        return;
    }
    int reserve = to_int(group(args,1));
    string mode = group(args,2);
    int limit = min(my_adventures() - reserve, group(args,3) == "" ? my_adventures() : to_int(group(args,3)));
    if (limit <= 0) { print("Already at reserve."); return; }
    protect_rollover();
    string output = group(args,4);
    if (output == "") output = get_property("doomboBurnOutput");
    if (!find(create_matcher("^(all|doombo|gems)$", output))) output = "quiet";
    string zone = group(args,5);
    boolean mimic = group(args,6) == "mimic";
    if (mimic && !mimic_owned()) abort("No Chest Mimic.");
    boolean [int] egg_unlocked = mimic_unlocked();
    familiar saved_familiar = active_familiar();
    int eggs_laid = 0;
    int [int] scores;
    int [int] targets;
    string [int] codes;
    // Locket: nearest room for each distinct code; wear the locket only while a room has unregistered demons.
    string [int] journal = locket_journal();
    boolean use_locket = locket_owned() && count(journal) < 26;
    if (mode == "locket") {
        if (count(journal) >= 26) { print("All 26 labyrinth demons are registered."); return; }
        if (!locket_owned()) abort("No Combat Lover's locket.");
    }
    int [string] by_code;
    string [int] target_zone;
    room [int] rooms;
    for part from 0 to (to_int(meta[2]) - 1) / 5000 {
        clear(rooms);
        if (!file_to_map(prefix() + meta[0] + "_" + part + ".txt", rooms)) abort("Incomplete map.");
        foreach id, r in rooms {
            int el = r.element_id;
            if (id < 0 || id >= 1333 * 1333 || r.state != "fight" || !(regions contains el)) continue;
            if (mode == "locket") {
                if (count(locket_needed(r.code, journal)) > 0 &&
                    (!(by_code contains r.code) || map_distance_squared(id) < map_distance_squared(by_code[r.code]))) by_code[r.code] = id;
                continue;
            }
            if (mode != "rotate" && mode != "balance" && mode != "goals" && mode != regions[el]) continue;
            if (zone != "" && !ends_with(to_lower_case(r.zone), " " + zone)) continue;
            int score = bold_count(r.code);
            if (zone == "" && score < (mode == "rotate" ? 3 : 2)) continue;
            if ((targets contains el) && (scores[el] > score || (scores[el] == score && !farther_room(id, r.zone, targets[el], target_zone[el])))) continue;
            scores[el] = score;
            targets[el] = id;
            codes[el] = r.code;
            target_zone[el] = r.zone;
        }
    }
    int [int] route;
    foreach region, id in targets {
        print(regions[region] + " " + scores[region] + "/3 bold at " + map_xy(id));
        route[count(route)] = region;
    }
    if (mode == "locket") {
        if (count(by_code) == 0) abort("No saved room has the missing demons.");
        route[0] = 1;
    }
    boolean checkpointed = false;
    if (mimic && saved_familiar != $familiar[Chest Mimic] && !switch_familiar($familiar[Chest Mimic])) abort("Could not switch to the Chest Mimic.");
    if (count(route) == 0) abort("No matching combat rooms. Check the zone and saved map.");
    int completed = 0;
    int start = my_adventures();
    string leg = leg_key();
    int initial_picks = item_amount(to_item(12415));
    string filter = output == "quiet" ? "gems" : output;
    int [item] totals;
    int [item] prior = loot_snapshot(filter);
    try {
        while (completed < limit && my_adventures() > reserve) {
            protect_rollover();
            if (!burn_idle() || leg != leg_key()) abort("Stopped for encounter, rollover or character state.");
            int target = route[completed % count(route)];
            if (mode == "goals") {
                foreach el in targets if (remaining(el) > remaining(target)) target = el;
                if (remaining(target) == 0) { print("Goals met for all routed regions."); break; }
            }
            // One Cocoon may not reach half HP when max HP is high, so keep casting while it still heals.
            for cast from 1 to 10 {
                if (my_hp() >= my_maxhp() * 0.5 || !have_skill($skill[Cannelloni Cocoon]) || my_mp() < mp_cost($skill[Cannelloni Cocoon])) break;
                int hp_before = my_hp();
                use_skill(1, $skill[Cannelloni Cocoon]);
                if (my_hp() <= hp_before) break;
            }
            if (my_hp() < my_maxhp() * 0.5) abort("Below half HP. Heal before resuming.");
            int before = my_adventures();
            int played = total_turns_played();
            if (mode == "balance") foreach el in targets
                if (item_amount(to_item(12415 + el)) < item_amount(to_item(12415 + target))) target = el;
            string code = codes[target];
            string xy = map_xy(targets[target]);
            if (mode == "locket") {
                // Pick the room code covering the most missing demons, nearest first.
                code = "";
                int best = 0;
                foreach c, id in by_code {
                    int n = count(locket_needed(c, journal));
                    if (n > best || (n == best && n > 0 && map_distance_squared(id) < map_distance_squared(by_code[code]))) { best = n; code = c; }
                }
                if (best == 0) { print("No saved room covers the remaining demons."); break; }
                xy = map_xy(by_code[code]);
            }
            if (use_locket && count(journal) < 26 && count(locket_needed(code, journal)) > 0 && !locket_worn()) {
                if (!checkpointed) {
                    if (!cli_execute("checkpoint")) abort("Cannot checkpoint gear before equipping the locket.");
                    checkpointed = true;
                }
                if (!equip($slot[acc3], locket_item()) || !locket_worn()) abort("Could not equip the Combat Lover's locket.");
                string names = "";
                foreach i in locket_needed(code, journal) names += (names == "" ? "" : ", ") + demon_label(i);
                print("Wearing Combat Lover's locket for " + names + ".");
            }
            if (before <= reserve || !burn_idle()) break;
            string page = visit_url("crimbo26.php?action=adventure&pos=" + xy, false);
            if (current_round() > 0) {
                string macro = "abort hppercentbelow 25; abort pastround 15; ";
                if (have_skill(to_skill(4034)) && my_mp() >= mp_cost(to_skill(4034)) + 30) macro += "skill 4034; ";
                if (have_skill(to_skill(4012))) macro += "while !mpbelow " + max(1, mp_cost(to_skill(4012)) + 30) + "; skill 4012; endwhile; ";
                int foe = to_int(last_monster());
                int [int] held = mimic_eggs_held();
                boolean egg = mimic && want_egg(foe, held, egg_unlocked);
                if (egg) macro = "abort hppercentbelow 25; skill 7494; " + macro;
                page = run_combat(macro + "attack; repeat");
                if (egg) {
                    int [int] now_held = mimic_eggs_held();
                    if (now_held[foe] > held[foe]) {
                        eggs_laid += 1;
                        print("Mimic egg: " + mimic_label(foe) + " (now holding " + now_held[foe] + ").");
                    } else print("Mimic egg for " + mimic_label(foe) + " not confirmed. Check mimicEggMonsters.", "orange");
                }
            }
            if (locket_worn() && count(journal) < 26) record_locket(page, journal);
            if (!burn_idle() || !get_property("_lastCombatWon").to_boolean() || get_property("_lastCombatLost").to_boolean())
                abort("Combat not confirmed at " + xy + ". Check the relay browser.");
            if (total_turns_played() != played + 1 || my_adventures() < reserve)
                abort("Unexpected turn count at " + xy + ". Check before resuming.");
            completed += 1;
            int [item] now = loot_snapshot(filter);
            int [item] gained;
            foreach it, n in now if (n > prior[it]) {
                gained[it] = n - prior[it];
                totals[it] += gained[it];
            }
            prior = now;
            if (output != "quiet") print("#" + completed + " " + (mode == "locket" ? "locket" : regions[target]) + " " + xy + " " +
                get_property("lastEncounter") + " - " + drop_line(gained));
            if (completed % 10 == 0) print(completed + " fights. Adventures left: " + my_adventures());
        }
    } finally {
        if (mimic) {
            if (active_familiar() != saved_familiar && !switch_familiar(saved_familiar)) print("Restore familiar manually: " + saved_familiar, "red");
            print("Mimic eggs laid: " + eggs_laid + ". Familiar: " + active_familiar() + ".");
        }
        if (checkpointed) {
            if (cli_execute("outfit checkpoint")) print("Gear restored after locket fights.");
            else print("Check gear: locket checkpoint restore failed.", "red");
        }
        print("Burn: " + completed + " confirmed fights. Adventures " + start + " -> " + my_adventures());
        print(filter + " totals: " + drop_line(totals));
        if (output == "quiet") print("Pickaxes gained: " + (item_amount(to_item(12415)) - initial_picks));
    }
}


// LoopTheSea appends the generated turn count to its late-daily command.
// Do not inherit an unbounded burn or run the loop from this adapter.
void sea_burn(string command, string [int] meta) {
    if (command == "sea") {
        print("Optional LoopTheSea late-daily command: doombo sea rotate doombo");
        print("Current loopTheSea_leg2LateDailyTurnBurnCommand: " + get_property("loopTheSea_leg2LateDailyTurnBurnCommand"));
        print("Preview only. No preferences changed.");
        return;
    }
    matcher args = create_matcher("^sea(?: (rotate|balance|default|hot|cold|spooky|stench|sleaze))?(?: (quiet|all|doombo|gems))? turns=([0-9]{1,5})$", command);
    if (!find(args)) abort("Expected doombo sea [MODE] [OUTPUT] turns=N");
    int turns = to_int(group(args,3));
    if (turns == 0) return;
    if (turns > my_adventures() || !can_interact() || my_fullness() > fullness_limit() ||
        my_spleen_use() > spleen_limit() || !burn_idle()) abort("Unsafe Sea burn state or insufficient adventures.");
    int reserve = my_adventures() - turns;
    string mode = group(args,1) == "" ? "rotate" : group(args,1);
    string output = group(args,2) == "" ? "doombo" : group(args,2);
    burn_turns("burn " + reserve + " " + mode + " " + turns + " " + output, meta);
    if (my_adventures() != reserve) abort("Sea burn ended off target. Check before continuing.");
}

// Raw rows of the room feed, kept so later runs fetch only changes.
// Key -1 holds the server cursor in bits.
record feed_row {
    int bits;   // element | exits << 3
    int code;   // three letters in base 26
    int proto;  // point of interest type, 0 for none
    int gate;   // guard tower room, 0 for none
};

string utc_stamp(int ms) {
    int secs = ms / 1000;
    // Civil date from days since 1970 (Gregorian, years after 2000).
    int z = secs / 86400 + 719468;
    int era = z / 146097;
    int doe = z - era * 146097;
    int yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
    int doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    int mp = (5 * doy + 2) / 153;
    int month = mp < 10 ? mp + 3 : mp - 9;
    int year = yoe + era * 400 + (month <= 2 ? 1 : 0);
    int day = doy - (153 * mp + 2) / 5 + 1;
    int clock = secs % 86400;
    return year + "-" + to_string(month, "%02d") + "-" + to_string(day, "%02d") + "T" +
        to_string(clock / 3600, "%02d") + ":" + to_string(clock / 60 % 60, "%02d") + ":" + to_string(clock % 60, "%02d");
}

string json_text(string raw) {
    matcher escape = create_matcher("\\\\u([0-9a-fA-F]{4})", raw);
    string text = raw;
    while (find(escape)) {
        int value = 0;
        string hex = to_lower_case(group(escape, 1));
        for i from 0 to 3 value = value * 16 + index_of("0123456789abcdef", char_at(hex, i));
        text = replace_string(text, group(escape, 0), entity_decode("&#" + value + ";"));
    }
    return replace_all(create_matcher("\\\\(.)", text), "$1");
}

// Zone words by "ELEMENT_POSITION", each list in letter order.
string [string, int] zone_words(string page) {
    string [string, int] words;
    matcher block = create_matcher("(?m)^\\s*var WORDS = (\\{.*\\});", page);
    if (!find(block)) return words;
    matcher lists = create_matcher('"([a-z]+_[123])" *: *\\[(.*?)\\]', group(block, 1));
    while (find(lists)) {
        string key = group(lists, 1);
        matcher word = create_matcher('"([^"\\\\]*(?:\\\\.[^"\\\\]*)*)"', group(lists, 2));
        while (find(word)) {
            string text = json_text(group(word, 1));
            words[key, count(words[key])] = to_upper_case(substring(text, 0, 1)) + substring(text, 1);
        }
    }
    return words;
}

// Guard towers: room -> [outer tower, open]. A reply without them changes nothing.
void read_towers(string json, int [int] outer, boolean [int] open) {
    matcher block = create_matcher('"towers" *: *\\{([^{}]*)\\}', json);
    if (!find(block)) return;
    clear(outer);
    clear(open);
    matcher tower = create_matcher('"([0-9]+)" *: *\\[ *([0-9]+) *, *([0-9]+) *\\]', group(block, 1));
    while (find(tower)) {
        outer[to_int(group(tower, 1))] = to_int(group(tower, 2));
        open[to_int(group(tower, 1))] = group(tower, 3) != "0";
    }
}

boolean behind_tower(int gate, int [int] outer, boolean [int] open) {
    int hops = 0;
    while (gate != 0 && (outer contains gate) && hops < 100) {
        if (!open[gate]) return true;
        gate = outer[gate];
        hops += 1;
    }
    return false;
}

string poi_label(int proto, int el) {
    string kind = el == 1 ? "Default" : to_upper_case(substring(regions[el], 0, 1)) + substring(regions[el], 1);
    if (proto == 7) return "Pile of " + kind + " Gems";
    if (proto == 15) return kind + " Tub";
    string [int] labels = {2:"Meat Mound", 3:"Gem Vein", 4:"Damned Elf", 5:"Sober Demon", 6:"Portals", 8:"Whiteboard",
        9:"Cardboard Box", 13:"Giant Vein of Gems", 14:"Accursed Oven", 16:"Helletype Terminal"};
    return labels contains proto ? labels[proto] : "POI type " + proto;
}

// Exits run north, east, south, west from the lowest bit. Whether north is the
// row above or below is read from the rooms: neighbours must agree on a shared door.
int north_step(feed_row [int] feed) {
    int above = 0;
    int below = 0;
    foreach id, r in feed {
        if (id < 0 || !(feed contains (id + 1333))) continue;
        int here = r.bits / 8;
        int next = feed[id + 1333].bits / 8;
        if ((here / 4 % 2) == (next % 2)) above += 1;
        if ((here % 2) == (next / 4 % 2)) below += 1;
    }
    return above >= below ? -1333 : 1333;
}

// Fetch every room, or just the changes since the last download, then rebuild
// the saved map. Reads only: no adventures, collections or choices.
// Returns false, with the reason printed, when the saved map was kept.
boolean map_failed(string reason) {
    print(reason, "red");
    return false;
}

boolean download_map(boolean full) {
    if (current_round() != 0 || handling_choice()) {
        print("Finish the current fight or choice before downloading the map.", "orange");
        return false;
    }
    string raw_file = prefix() + "feed.txt";
    feed_row [int] feed;
    if (!full) file_to_map(raw_file, feed);
    int since = feed contains -1 ? max(0, feed[-1].bits - 50) : 0;
    string page = visit_url("crimbo26.php", false);
    string [string, int] words = zone_words(page);
    string [int] kinds = {1:"physical", 2:"hot", 3:"cold", 4:"stench", 5:"spooky", 6:"sleaze"};
    if (count(words["all_3"]) != 26) return map_failed("No zone names on the Labyrinth page. Map unchanged.");
    foreach i, kind in kinds if (count(words[kind + "_1"]) != 26 || count(words[kind + "_2"]) != 26)
        return map_failed("Unexpected " + kind + " zone names. Map unchanged.");
    int [int] outer;
    boolean [int] open;
    read_towers(page, outer, open);
    boolean [int] used;
    boolean listed = false;
    boolean more = true;
    int pages = 0;
    int changed = 0;
    print(since == 0 ? "Downloading the whole map." : "Downloading map changes since the last run.");
    while (more && pages < 400) {
        string json = visit_url("crimbo26.php?action=updates&since=" + since + "&mine=1", false);
        pages += 1;
        matcher header = create_matcher('^ *[{]"seq":([0-9]+),"rooms":', json);
        int stop = find(header) ? array_end(json, end(header)) : -1;
        if (stop < 0 || !find(create_matcher("[}]\\s*$", json)))
            return map_failed("Could not read the map response. Map unchanged.");
        int seq = to_int(group(header, 1));
        more = feed_more(json, stop);
        if (seq < since || (more && seq == since)) return map_failed("Unexpected map sequence. Map unchanged.");
        string batch = substring(json, end(header), stop);
        if (!starts_with(batch, "[") || !ends_with(batch, "]")) return map_failed("Invalid map rows. Map unchanged.");
        int expected = 0;
        matcher opening = create_matcher("\\[[0-9]+,", batch);
        while (find(opening)) expected += 1;
        int parsed = 0;
        matcher row = create_matcher('\\[([0-9]+),([0-9]+),([0-9]+),([0-9]+),(?:"[^"\\\\]*(?:\\\\.[^"\\\\]*)*"|null|0),([0-9]+|null)[,\\]]', batch);
        while (find(row)) {
            int id = to_int(group(row, 1));
            if (id >= 1333 * 1333) return map_failed("Invalid room ID. Map unchanged.");
            feed_row r;
            r.bits = to_int(group(row, 2));
            r.code = to_int(group(row, 3));
            r.proto = to_int(group(row, 4));
            r.gate = group(row, 5) == "null" ? 0 : to_int(group(row, 5));
            feed[id] = r;
            parsed += 1;
        }
        if (parsed != expected) return map_failed("Read " + parsed + " of " + expected + " rooms on page " + pages + ". Map unchanged.");
        changed += parsed;
        read_towers(json, outer, open);
        if (contains_text(json, '"spent"')) {
            clear(used);
            filter_ids(json, "spent", used);
            optional_ids(json, "acchidden", used);
            listed = true;
        }
        since = seq;
        if (pages % 10 == 0) print(pages + " pages, " + changed + " rooms read.");
    }
    if (!listed) return map_failed("No list of used rooms. Map unchanged.");
    feed_row cursor;
    cursor.bits = since;
    feed[-1] = cursor;
    if (!map_to_file(feed, raw_file)) return map_failed("Cannot save the room feed. Map unchanged.");
    if (more) {
        print("More pages remain after " + pages + ". Run doombo map again to continue. Saved map unchanged.", "orange");
        return false;
    }

    string letters = "abcdefghijklmnopqrstuvwxyz";
    room [int] built;
    int fights = 0;
    foreach id, r in feed {
        int el = r.bits % 8;
        if (id < 0 || !(kinds contains el) || r.code >= 17576) continue;
        int first = r.code / 676;
        int second = r.code / 26 % 26;
        int third = r.code % 26;
        room made;
        // Tower rooms start guard fights, so burns must not pick them.
        made.state = behind_tower(r.gate, outer, open) ? "locked" : r.proto == 10 ? "tower" : "fight";
        made.code = char_at(letters, first) + char_at(letters, second) + char_at(letters, third);
        made.element_id = el;
        made.zone = "The " + words[kinds[el] + "_1", first] + " " + words[kinds[el] + "_2", second] + " " + words["all_3", third];
        made.poi = made.state != "fight" || r.proto == 0 || used[id] ? "-" : poi_label(r.proto, el);
        if (made.state == "fight") fights += 1;
        built[id] = made;
    }
    if (fights == 0) return map_failed("No open rooms in the download. Map unchanged.");

    // A door with no room behind it is a wall to dig.
    int north = north_step(feed);
    int [int] step = {0:north, 1:1, 2:-north, 3:-1};
    string [int] digs;
    foreach id, r in feed {
        if (!(built contains id) || built[id].state != "fight") continue;
        int exits = r.bits / 8;
        foreach i, move in step {
            int target = id + move;
            boolean edge = (i == 1 && id % 1333 == 1332) || (i == 3 && id % 1333 == 0) || target < 0 || target >= 1333 * 1333;
            if (exits % 2 == 1 && !edge && !(feed contains target) && !(digs contains target)) digs[target] = "Next to " + built[id].zone;
            exits = exits / 2;
        }
    }

    // Compare with the saved map before replacing it.
    string [int] manifest;
    file_to_map(prefix() + "current.txt", manifest);
    string [int] meta = split_string(manifest[0], ",");
    boolean saved = count(meta) == 4 && to_int(meta[2]) > 0;
    if (saved) {
        room [int] old;
        for part from 0 to (to_int(meta[2]) - 1) / 5000 {
            room [int] rooms;
            if (!file_to_map(prefix() + meta[0] + "_" + part + ".txt", rooms)) return map_failed("Missing map part. Map unchanged.");
            foreach id, r in rooms old[id] = r;
        }
        int known, kept, same, labels, walls, found, missed_wall;
        foreach id, r in old {
            if (r.state == "fight") {
                known += 1;
                if (!(built contains id) || built[id].state == "locked") continue;
                kept += 1;
                if (built[id].code == r.code && built[id].element_id == r.element_id) same += 1;
                if (built[id].poi == r.poi) labels += 1;
            } else if (r.state == "dig" && !(feed contains id)) {
                walls += 1;
                if (digs contains id) found += 1;
            }
        }
        print("Check against the saved map: " + kept + "/" + known + " rooms found, " + same + " same zone, " +
            labels + " same point of interest, " + found + "/" + walls + " unopened walls found.");
        if (kept < known * 0.95 || same < kept * 0.99)
            return map_failed("The download disagrees with the saved map. Saved map unchanged.");
        // New walls can only come from new rooms or newly read doors.
        foreach id in digs {
            if (old contains id) continue;
            boolean fresh = false;
            foreach i, move in step
                if ((built contains (id + move)) && (!(old contains (id + move)) || old[id + move].state != "fight")) fresh = true;
            if (!fresh) missed_wall += 1;
        }
        if (walls > 0 && (found < walls * 0.9 || missed_wall > count(digs) * 0.1)) {
            print("Wall check failed (" + missed_wall + " unexplained). Keeping the saved map's unopened walls instead.", "orange");
            clear(digs);
            foreach id, r in old if (r.state == "dig" && !(feed contains id)) digs[id] = r.zone;
        }
    } else print("No saved map to check against. Compare a few walls in game before buying picks.", "orange");
    foreach id, zone in digs {
        room wall;
        wall.state = "dig";
        wall.code = "-";
        wall.zone = zone;
        wall.poi = "-";
        built[id] = wall;
    }

    // Write the unused slot, then switch. An interrupted save leaves the old map active.
    string target_slot = saved && meta[0] == "a" ? "b" : "a";
    room [int] chunk;
    int written = 0;
    foreach id, r in built {
        chunk[id] = r;
        written += 1;
        if (count(chunk) == 5000 || written == count(built)) {
            if (!map_to_file(chunk, prefix() + target_slot + "_" + ((written - 1) / 5000) + ".txt")) return map_failed("Cannot save the map. Saved map unchanged.");
            clear(chunk);
        }
    }
    int now_ms = now_to_int();
    string stamp = utc_stamp(now_ms);
    string [int] index;
    index[0] = target_slot + "," + now_ms + "," + written + "," + stamp;
    if (!map_to_file(index, prefix() + "current.txt")) return map_failed("Cannot switch to the new map.");
    print("Map saved " + stamp + " UTC: " + fights + " rooms, " + count(digs) + " walls, " + changed + " rows in " + pages + " page(s).", "green");
    return true;
}

// doombo auto: pick the best gem source by itself.
// Order: pickaxes, diamond bonanza, piles for the first step, piles for the second,
// diamond veins, piles under the minimum size, element veins, diamond-room fights, then any bonanza left.

int owned_anywhere(item it) {
    return it == $item[none] ? 0 : item_amount(it) + closet_amount(it) + storage_amount(it) + equipped_amount(it);
}

// Step 1 saves for the 100-gem off-hand and the 1,000-gem Grimoire. Owning one
// drops its price from the target, so buying it never looks like lost progress.
int first_step(int el) {
    int tier = 12424 + (el - 1) * 5;
    // The used book (12501-12506) stays owned even if an ascension removes the skill.
    boolean book = owned_anywhere(to_item(tier + 1)) > 0 || owned_anywhere(to_item(12500 + el)) > 0 ||
        have_skill(to_skill(255 + el));
    return (book ? 0 : 1000) + (owned_anywhere(to_item(tier)) > 0 ? 0 : 100);
}

int auto_gap(int el, boolean second) {
    return max(0, first_step(el) + (second ? 10000 : 0) - gems_owned(el));
}

// Owned digging tools add a gem to some veins.
item vein_tool() {
    foreach name in $strings[7-Foot Dwarven mattock, Mer-kin digpick, Dwarvish War Mattock] {
        item it = to_item(name);
        if (it != $item[none] && (item_amount(it) > 0 || equipped_amount(it) > 0) && can_equip(it)) return it;
    }
    return $item[none];
}

string [int] map_meta() {
    string [int] manifest;
    file_to_map(prefix() + "current.txt", manifest);
    string [int] meta = split_string(manifest[0], ",");
    if (count(meta) != 4 || to_int(meta[2]) <= 0) abort("No saved map. Run doombo map.");
    return meta;
}

// Pickaxes in auto: the user's approved limits, per leg.
int auto_pick_limit = 3;
int auto_pick_price = 1000000;
int auto_pick_meat = 2800000;

record pick_plan {
    int owned;
    int bought;     // this leg, including picks bought by hand
    int buy;        // picks auto may still buy
    int spent;      // this leg, coupons included
    int cost;       // expected cost of the remaining purchases
    string note;
    int [int] walls;   // farthest first
    int [int] count;   // walls by region
    boolean [int] adjacent;
};

// Elements whose Proclamation is missing, or the default region once all are had.
boolean [int] pick_regions() {
    boolean [int] out;
    for el from 2 to 6 {
        item decree = to_item(12512 + el);
        if (contains_text(get_property("doomboProclaimed"), regions[el])) continue;
        if (decree != $item[none] && owned_anywhere(decree) + display_amount(decree) > 0) continue;
        out[el] = true;
    }
    if (count(out) == 0) out[1] = true;
    return out;
}

// Two legs of three need six a day. A cap the user set still applies.
int auto_pick_cap() {
    return get_property("doomboDailyPickCap") == "" ? 6 : daily_pick_cap();
}

pick_plan plan_picks(string [int] meta) {
    pick_plan plan;
    if (!cli_execute("refresh inventory")) abort("Cannot verify pickaxe inventory.");
    plan.owned = item_amount(to_item(12415));
    plan.bought = leg_ledger(1);
    plan.spent = leg_ledger(2);
    // Uncle P's price rises 100,000 per pick and resets each leg, so the live
    // tier also counts picks bought by hand.
    int fixed = have_skill(to_skill(6035)) ? 5 : 0;
    int pants = mining_pants() == $item[none] ? 0 : 5;
    boolean black = have_effect($effect[Black Day]) > 0;
    int active = fixed + (pants > 0 && equipped_item($slot[pants]) == mining_pants() ? 5 : 0) + (black ? 10 : 0) +
        (have_effect($effect[Sleazy Jellied]) > 0 ? 10 : 0);
    int quote = pick_quote();
    int base = round(quote * 100.0 / (100 - active));
    if (base < 1000000 || base % 100000 != 0 || base / 100 * (100 - active) != quote)
        plan.note = "Uncle P's price could not be verified, so no picks will be bought.";
    else {
        int tier = (base - 1000000) / 100000;
        // Price unrecorded picks without a coupon, so the estimate runs high.
        for i from plan.bought upto tier - 1 plan.spent += (10000 + 1000 * i) * (100 - fixed - pants);
        plan.bought = max(plan.bought, tier);
        int allowed = max(0, min(auto_pick_limit - plan.bought, auto_pick_cap() - picks_today()));
        if (allowed < auto_pick_limit - plan.bought) plan.note = "The daily cap of " + auto_pick_cap() + " picks limits this leg. Change it with doombo mine cap.";
        item ticket = $item[post-holiday sale coupon];
        int held = item_amount(ticket);
        for i from 1 upto allowed {
            // A held coupon covers one pick. The rest come from the mall.
            int coupon = 0;
            if (i == 1 && black) held += 1;
            else if (i > held) {
                int market = can_interact() ? mall_price(ticket) : 0;
                coupon = market > 0 && market < base / 10 ? market : -1;
            }
            int price = base / 100 * (100 - fixed - pants - (coupon >= 0 ? 10 : 0));
            int all_in = price + max(0, coupon);
            if (price > auto_pick_price || plan.spent + plan.cost + all_in > auto_pick_meat || plan.cost + all_in > my_meat()) {
                plan.note = "The next pick would pass a Meat limit.";
                break;
            }
            plan.buy += 1;
            plan.cost += all_in;
            base += 100000;
        }
    }
    if (plan.owned > auto_pick_limit) {
        plan.buy = 0;
        plan.cost = 0;
        plan.note = "Holding " + plan.owned + " picks, more than one leg's worth. Auto leaves them alone. Dig them with doombo mine run 0 0 N.";
    }
    boolean [int] wanted = pick_regions();
    foreach el in wanted plan.count[el] = 0;
    boolean [string] tried = tried_walls();
    boolean [int] opened;
    file_to_map(prefix() + "opened.txt", opened);
    int [string] biomes;
    string [int] sites;
    room [int] rooms;
    for part from 0 to (to_int(meta[2]) - 1) / 5000 {
        clear(rooms);
        if (!file_to_map(prefix() + meta[0] + "_" + part + ".txt", rooms)) abort("Incomplete map.");
        foreach id, r in rooms {
            if (r.state == "fight") biomes["Next to " + r.zone] = r.element_id;
            else if (r.state == "dig" && id >= 0 && id < 1333 * 1333 && !opened[id] && !tried[map_xy(id)]) sites[id] = r.zone;
        }
    }
    foreach id, zone in sites {
        plan.adjacent[id] = true;
        if (!(wanted contains biomes[zone])) continue;
        plan.walls[count(plan.walls)] = id;
        plan.count[biomes[zone]] += 1;
    }
    sort plan.walls by -map_distance_squared(value);
    return plan;
}

void print_picks(pick_plan plan) {
    string targets = "";
    foreach el, n in plan.count targets += (targets == "" ? "" : ", ") + regions[el] + " (" + n + " walls)";
    print("Pickaxes: " + plan.owned + " owned, " + plan.bought + "/" + auto_pick_limit + " bought this leg. Can buy " + plan.buy +
        " for about " + to_string(plan.cost, "%,d") + " Meat. Spent this leg: about " + to_string(plan.spent, "%,d") + " of " + to_string(auto_pick_meat, "%,d") + ".");
    print("Digging next to: " + targets + ", farthest first" + (count(plan.walls) > 0 ? ", from " + map_xy(plan.walls[0]) : "") + ".");
    if (plan.note != "") print(plan.note, "orange");
}

// Digging costs no adventures. Only an unverified state or purchase stops auto.
void auto_picks() {
    string pref = get_property("choiceAdventure1650");
    if (pref != "" && pref != "0") {
        print("Skipping pickaxes: choice 1650 is automated.", "orange");
        return;
    }
    pick_plan plan = plan_picks(map_meta());
    print_picks(plan);
    if (plan.owned > auto_pick_limit || plan.owned + plan.buy == 0) return;
    if (count(plan.walls) == 0) { print("No walls to dig there.", "orange"); return; }
    mining_run run;
    run.gentle = true;
    run.ceiling = auto_pick_price;
    run.budget = max(0, auto_pick_meat - plan.spent);
    run.limit = plan.owned + plan.buy;
    run.daily = picks_today();
    // The leg allowance also binds inside purchase_pick.
    run.cap = min(auto_pick_cap(), run.daily + plan.buy);
    run.start_turns = my_adventures();
    run.leg = leg_key();
    item original = equipped_item($slot[pants]);
    boolean [string] tried = tried_walls();
    boolean [int] opened;
    file_to_map(prefix() + "opened.txt", opened);
    boolean [int] wanted = pick_regions();
    int stale = 0;
    boolean retarget = false;
    try {
        foreach rank, id in plan.walls {
            if (tried[map_xy(id)]) continue;
            if (item_amount(to_item(12415)) == 0 && (run.daily >= run.cap || run.spent >= run.budget)) break;
            int completed = run.digs;
            run.rare = false;
            if (dig_wall(run, map_xy(id), tried) || run.windfall) break;
            stale = run.digs == completed ? stale + 1 : 0;
            if (stale >= 8) { print("Too many stale walls. No more digging this run.", "orange"); break; }
            if (run.rare && run.digs > completed && dig_cluster(run, id, plan.adjacent, opened, tried)) break;
            // A new Proclamation changes which walls are worth digging.
            boolean [int] now = pick_regions();
            foreach el in wanted if (!(now contains el)) retarget = true;
            if (retarget) break;
        }
    } finally {
        if (equipped_item($slot[pants]) != original && !equip($slot[pants], original))
            print("Restore pants manually: " + original, "red");
        if (run.windfall) print("Pickaxe windfall! Digging stopped with " + item_amount(to_item(12415)) + " picks in hand.", "green");
        print("Auto pickaxes: " + run.digs + " digs, " + run.purchased + " bought, " + run.spent + " Meat spent. Holding " +
            item_amount(to_item(12415)) + " picks and " + item_amount(to_item(12463)) + " shards.");
    }
    if (retarget && !run.windfall) {
        print("Proclamation found. Choosing new walls.", "green");
        auto_picks();
    }
}

// doombo flip: buy pickaxes from Uncle P's and list them in your mall store.
// The leg's tier is shared with mine run and auto, so their picks raise the price too.
int flip_margin = 100000;   // least profit a pick must leave
int flip_floor = 1000000;   // Meat always kept on hand
int flip_default = 5;

// Picks never listed or dug. The display case counts first.
int pick_reserve() {
    string saved = get_property("doomboPickReserve");
    return saved == "" ? 1 : max(1, to_int(saved));
}

int reserve_left() {
    return max(0, pick_reserve() - display_amount(to_item(12415)));
}

// Cheapest pickaxe in another store, from a fresh mall search. 0 if there is none.
// searchmall prints one line per price, such as "  3 @ 1,875,000 meat", with every
// store at that price added together. Your own listing is taken out, so flip never
// undercuts itself.
int cheapest_pick() {
    item pick = to_item(12415);
    int own = shop_amount(pick) > 0 ? shop_price(pick) : 0;
    int best = 0;
    matcher rows = create_matcher("(?m)^\\s*([0-9,]+) @ ([0-9,]+) meat\\s*$", cli_execute_output("searchmall Crimbonium pickaxe"));
    while (find(rows)) {
        int amount = to_int(group(rows, 1));
        int price = to_int(group(rows, 2));
        // 16,777,215 is KoLmafia's "unlimited": Uncle P's own shop, not a seller.
        if (amount >= 16777215) continue;
        if (price == own) amount -= shop_amount(pick);
        if (amount > 0 && price > 0 && (best == 0 || price < best)) best = price;
    }
    return best;
}

record flip_plan {
    int cheapest;
    int sell;          // listing price: one Meat under the cheapest other listing
    int held;          // picks in inventory now
    int keep;          // of those, kept back for the reserve
    int [int] cost;    // each pick's expected cost, coupon included
    string [int] how;
    string why;        // asked, margin, meat, price or market
    string stop;
};

flip_plan plan_flip(int wanted, int budget) {
    flip_plan plan;
    if (!cli_execute("refresh inventory")) abort("Cannot verify pickaxe inventory.");
    plan.held = item_amount(to_item(12415));
    plan.keep = min(plan.held, reserve_left());
    plan.cheapest = cheapest_pick();
    if (plan.cheapest <= 0) {
        plan.why = "market";
        plan.stop = "No pickaxes in other mall stores, so there is no price to sell at.";
        return plan;
    }
    plan.sell = plan.cheapest - 1;
    int fixed = have_skill(to_skill(6035)) ? 5 : 0;
    int pants = mining_pants() == $item[none] ? 0 : 5;
    boolean black = have_effect($effect[Black Day]) > 0;
    int active = fixed + (pants > 0 && equipped_item($slot[pants]) == mining_pants() ? 5 : 0) + (black ? 10 : 0) +
        (have_effect($effect[Sleazy Jellied]) > 0 ? 10 : 0);
    int quote = pick_quote();
    int base = round(quote * 100.0 / (100 - active));
    if (base < 1000000 || base % 100000 != 0 || base / 100 * (100 - active) != quote) {
        plan.why = "price";
        plan.stop = "Uncle P's pickaxe price could not be verified.";
        return plan;
    }
    item ticket = $item[post-holiday sale coupon];
    int held = item_amount(ticket);
    int spent = 0;
    for i from 1 upto wanted {
        int coupon = 0;
        string how = "held coupon";
        if (i == 1 && black) { held += 1; how = "Black Day"; }
        else if (i > held) {
            int market = can_interact() ? mall_price(ticket) : 0;
            coupon = market > 0 && market < base / 10 ? market : -1;
            how = coupon >= 0 ? "coupon " + to_string(coupon, "%,d") : "no coupon";
        }
        int all_in = base / 100 * (100 - fixed - pants - (coupon >= 0 ? 10 : 0)) + max(0, coupon);
        if (all_in > plan.sell - flip_margin) {
            plan.why = "margin";
            plan.stop = "Pick " + i + " would cost " + to_string(all_in, "%,d") + " Meat, leaving less than " +
                to_string(flip_margin, "%,d") + " profit.";
            return plan;
        }
        if (spent + all_in > budget) {
            plan.why = "meat";
            plan.stop = "Pick " + i + " would leave less than " + to_string(flip_floor, "%,d") + " Meat on hand.";
            return plan;
        }
        plan.cost[i] = all_in;
        plan.how[i] = how;
        spent += all_in;
        base += 100000;
    }
    plan.why = "asked";
    plan.stop = "Stopping at " + wanted + " picks as asked.";
    return plan;
}

void print_flip(flip_plan plan) {
    if (plan.sell > 0)
        print("Cheapest pickaxe in another store: " + to_string(plan.cheapest, "%,d") + " Meat. Listing at " + to_string(plan.sell, "%,d") + ".");
    int total = 0;
    int profit = 0;
    foreach i, c in plan.cost {
        print("Pick " + i + ": " + to_string(c, "%,d") + " Meat (" + plan.how[i] + "), about " + to_string(plan.sell - c, "%,d") + " profit.");
        total += c;
        profit += plan.sell - c;
    }
    if (count(plan.cost) > 0)
        print(count(plan.cost) + " picks for about " + to_string(total, "%,d") + " Meat, about " + to_string(profit, "%,d") +
            " profit if they sell at that price.");
    if (plan.why == "asked") print(plan.stop); else print(plan.stop, "orange");
    print("Reserve: " + pick_reserve() + " pick(s) are never listed. Display case: " + display_amount(to_item(12415)) +
        ". Kept in inventory: " + reserve_left() + ". Change with doombo flip keep N.");
    if (reserve_left() > 0)
        print("Tip: display put 1 Crimbonium pickaxe keeps the reserve away from flip, auto and inventory cleaners.", "orange");
    if (reserve_left() > plan.held && count(plan.cost) > 0)
        print("The first " + min(count(plan.cost), reserve_left() - plan.held) + " pick(s) bought stay in inventory for the reserve.");
    if (plan.held > plan.keep) print("Also lists " + (plan.held - plan.keep) + " pick(s) you already hold.");
}

// List every pick above the reserve at one price. Returns how many were added.
int list_picks(int price) {
    item pick = to_item(12415);
    if (!cli_execute("refresh inventory")) abort("Cannot verify pickaxe inventory.");
    int n = item_amount(pick) - reserve_left();
    if (n <= 0) return 0;
    int before = shop_amount(pick);
    if (!put_shop(price, 0, n, pick) || shop_amount(pick) != before + n)
        abort("Could not confirm the mall listing of " + n + " pick(s). Check your store and inventory.");
    print("Listed " + n + " pick(s) at " + to_string(price, "%,d") + " Meat. Store holds " + shop_amount(pick) + ".");
    return n;
}

void run_flip(int wanted) {
    item pick = to_item(12415);
    if (!can_interact()) abort("Flipping needs mall access.");
    if (!have_shop()) abort("You need a mall store to flip pickaxes.");
    if (current_round() != 0 || handling_choice()) abort("Finish your encounter before flipping.");
    int budget = my_meat() - flip_floor;
    flip_plan plan = plan_flip(wanted, budget);
    print_flip(plan);
    if (plan.why == "market") abort("No mall price for pickaxes. Nothing bought.");
    if (plan.why == "price") abort("Cannot verify Uncle P's price. Nothing bought.");
    if (count(plan.cost) == 0 && plan.why == "meat") abort("Meat is low: keep " + to_string(flip_floor, "%,d") + " on hand. Nothing bought.");
    mining_run run;
    run.worth = plan.sell - flip_margin;
    run.ceiling = run.worth;
    run.budget = max(0, budget);
    run.daily = picks_today();
    // Flip ignores the digging cap, but its picks still count in the daily record.
    run.cap = run.daily + wanted;
    run.start_turns = my_adventures();
    run.leg = leg_key();
    item original = equipped_item($slot[pants]);
    int listed = 0;
    int top = 0;
    try {
        // Picks already held go up first, so none sit in inventory.
        listed += list_picks(plan.sell);
        if (count(plan.cost) == 0) print("Nothing worth flipping.", "orange");
        else while (run.purchased < wanted) {
            int before = run.spent;
            if (!purchase_pick(run)) break;
            top = max(top, run.spent - before);
            // List right away, at today's market but never under cost plus the margin.
            int fresh = cheapest_pick();
            if (fresh <= 0) abort("Pickaxe listings vanished from the mall. The new pick is in inventory.");
            int price = max(fresh - 1, top + flip_margin);
            if (price > fresh - 1) print("The market fell to " + to_string(fresh, "%,d") + ". Listing at cost plus margin.", "orange");
            listed += list_picks(price);
            run.worth = fresh - 1 - flip_margin;
            run.ceiling = run.worth;
        }
    } finally {
        if (equipped_item($slot[pants]) != original && !equip($slot[pants], original))
            print("Restore pants manually: " + original, "red");
        print("Flip: bought " + run.purchased + " pick(s) for " + to_string(run.spent, "%,d") + " Meat, listed " + listed +
            ". Store holds " + shop_amount(pick) + " at " + to_string(shop_price(pick), "%,d") + " Meat. Holding " + item_amount(pick) + ".");
    }
}

void flip_command(string command) {
    matcher keep = create_matcher("^flip keep ([1-9][0-9]?)$", command);
    if (find(keep)) {
        set_property("doomboPickReserve", group(keep, 1));
        print("Keeping " + pick_reserve() + " pick(s) out of flips.");
        return;
    }
    matcher args = create_matcher("^flip(?: (preview))?(?: ([1-9][0-9]?))?$", command);
    if (!find(args)) {
        print("doombo flip preview [PICKS], doombo flip [PICKS] (default " + flip_default + ") or doombo flip keep N");
        return;
    }
    int wanted = group(args, 2) == "" ? flip_default : to_int(group(args, 2));
    if (group(args, 1) == "") { run_flip(wanted); return; }
    print_flip(plan_flip(wanted, my_meat() - flip_floor));
    print("Preview only. Nothing bought or listed.");
}

// Smallest pile worth taking before diamond veins, in gems. A vein turn gives
// about 4.5 diamonds, worth roughly 14 to 22 elemental gems in December 2026.
int min_pile() {
    string saved = get_property("doomboMinPile");
    return find(create_matcher("^[0-9]{1,3}$", saved)) ? to_int(saved) : 20;
}

// The element auto mines with all its vein adventures: 1 (diamonds) by default.
// 0 ("goals") mines diamonds, then elements, only up to each gem target.
int vein_gem() {
    string saved = get_property("doomboVeinGem");
    if (saved == "goals") return 0;
    foreach el, name in regions if (name == saved) return el;
    return 1;
}

string vein_gem_name() {
    return vein_gem() == 0 ? "goals" : regions[vein_gem()];
}

record auto_plan {
    int left;
    int [int] stock;
    int [int] taken;
    int [int] reach;
    int [int, int] sizes;   // reachable piles by element, largest first
};

// Largest pile first across every element still short, as a real run does.
void preview_piles(auto_plan plan, boolean second, int least) {
    boolean all = vein_gem() != 0;
    if (all && second) return;
    int [int] gap;
    int [int] used;
    int [int] gained;
    for el from 2 to 6 gap[el] = all ? 999999 : first_step(el) + (second ? 10000 : 0) - plan.stock[el];
    while (plan.left > 0) {
        int best = 0;
        int size = 0;
        for el from 2 to 6 {
            if (gained[el] >= gap[el] || plan.taken[el] >= count(plan.sizes[el])) continue;
            int next = plan.sizes[el, plan.taken[el]];
            if (next >= least && next > size) { best = el; size = next; }
        }
        if (best == 0) break;
        used[best] += 1;
        gained[best] += size;
        plan.taken[best] += 1;
        plan.stock[best] += size;
        plan.left -= 1;
    }
    for el from 2 to 6 if (used[el] > 0)
        print((least > 0 || min_pile() == 0 ? "Piles " : "Small piles ") + regions[el] + ": " + used[el] + " adventures for about " + gained[el] + (all ? " gems." : " of " + gap[el] + " needed."));
}

void auto_preview(int floor, boolean fights, boolean dig) {
    string [int] meta = map_meta();
    load_pile_list();
    string [int] journal;
    file_to_map(prefix() + "piles.txt", journal);
    pile_history(journal);
    string [int] visited;
    file_to_map(prefix() + "harvest.txt", visited);
    int [int] known;
    file_to_map(prefix() + "requirements.txt", known);
    int [int] veins;
    int [int, int] piles;
    boolean [int] seen;
    int bonanzas = 0;
    room [int] rooms;
    for part from 0 to (to_int(meta[2]) - 1) / 5000 {
        clear(rooms);
        if (!file_to_map(prefix() + meta[0] + "_" + part + ".txt", rooms)) abort("Incomplete map.");
        foreach id, r in rooms {
            if (starts_with(r.poi, "Pile of ")) seen[id] = true;
            if (r.state != "fight") continue;
            if (r.poi == "Gem Vein" && !(visited contains id)) veins[r.element_id] += 1;
            else if (r.poi == "Giant Vein of Gems" && r.element_id == 1) bonanzas += 1;
            else if (starts_with(r.poi, "Pile of ") && !(journal contains id)) piles[r.element_id, count(piles[r.element_id])] = id;
        }
    }
    auto_plan plan;
    plan.left = max(0, my_adventures() - floor);
    print("Map saved " + meta[3] + " UTC. " + plan.left + " adventures to spend above " + floor + ".");
    foreach el, name in regions {
        plan.stock[el] = gems_owned(el);
        print(name + " " + to_item(12415 + el) + ": " + plan.stock[el] + ", first step " + first_step(el) + ", then " + (first_step(el) + 10000) + ".");
    }
    if (dig) print_picks(plan_picks(meta));
    else print("Pickaxes: skipped.");
    boolean claim = can_collect();
    print("Bonanza: " + (claim ? "open. " + bonanzas + " giant diamond veins on the map." : "not available."));
    if (claim && plan.left > 0) plan.left -= 1;
    int least = min_pile();
    int fresh = 0;
    foreach id in listed_req if (!(seen contains id) && !(journal contains id)) fresh += 1;
    if (fresh > 0) print(fresh + " listed piles are not on your saved map yet. Auto updates the map first.");
    print("Smallest pile before diamond veins: " + least + " gems (doombo auto minpile N).");
    boolean all_piles = vein_gem() != 0;
    for el from 2 to 6 {
        int gap = auto_gap(el, true);
        if (gap == 0 && !all_piles) continue;
        plan.reach[el] = pile_projection(el) + pile_buffs(el, 999, false) + pile_potion_bonus(el);
        int big, big_gems, small, small_gems, far, guessed;
        int [int] sizes;
        foreach i, id in piles[el] {
            int need = pile_need(id, el, known);
            int size = need > 0 ? need * 2 : round((map_distance_squared(id) ** 0.5) / 10.0);
            if (size > plan.reach[el] * 2) { far += 1; continue; }
            if (need == 0) guessed += 1;
            sizes[count(sizes)] = size;
            if (size >= least) { big += 1; big_gems += size; }
            else { small += 1; small_gems += size; }
        }
        sort sizes by -value;
        foreach i, size in sizes plan.sizes[el, i] = size;
        int total = big_gems + small_gems;
        print("Pile supply " + regions[el] + ": about " + big_gems + " gems in " + big + " piles" +
            (small > 0 ? ", plus " + small_gems + " in " + small + " small ones" : "") +
            (all_piles ? "" : ", for " + gap + " needed" + (total < gap ? ". Short " + (gap - total) : "")) + "." +
            (far > 0 ? " " + far + " need more than " + plan.reach[el] + " resistance." : "") +
            (guessed > 0 ? " " + guessed + " sizes are guesses." : ""), !all_piles && total < gap ? "orange" : "");
    }
    foreach second in $booleans[false, true] preview_piles(plan, second, least);
    // Diamonds have no piles and go straight to the second step. Small piles still
    // beat elemental veins, so they come between the two.
    foreach elemental in $booleans[false, true] {
        if (elemental && least > 0) foreach second in $booleans[false, true] preview_piles(plan, second, 0);
        int gem = vein_gem();
        if (!elemental && gem > 0) {
            if (plan.left > 0 && veins[gem] > 0) {
                int used = min(plan.left, veins[gem]);
                plan.left -= used;
                veins[gem] -= used;
                plan.stock[gem] += used * 4;
                print("Veins " + regions[gem] + ": " + used + " adventures for about " + (used * 4) + " gems. " + (veins[gem] + used) + " on the map (doombo auto veins).");
            }
            continue;
        }
        foreach second in $booleans[false, true] foreach el, name in regions {
            if ((el > 1) != elemental || (second && el == 1)) continue;
            int gap = first_step(el) + (second || el == 1 ? 10000 : 0) - plan.stock[el];
            if (gap <= 0 || plan.left <= 0 || veins[el] == 0) continue;
            int used = min(min(plan.left, veins[el]), ceil(gap / 4.0));
            plan.left -= used;
            veins[el] -= used;
            plan.stock[el] += used * 4;
            print("Veins " + name + ": " + used + " adventures for about " + (used * 4) + " of " + gap + " needed. " + (veins[el] + used) + " on the map.");
        }
    }
    int left = plan.left;
    print(left == 0 ? "No adventures left for fights." : fights && burn_idle() ? "Fights: " + left + " adventures in the farthest diamond room." :
        left + " adventures left over, no fights.");
    item tool = vein_tool();
    print("Vein tool: " + (tool == $item[none] ? "none owned." : to_string(tool) + ".") + " Infernal chisels: " + item_amount(to_item(12480)) + ".");
    print("Estimates only. Nothing spent, equipped or cast.");
}

record auto_total {
    int turns;
    int gems;
};

int all_gems() {
    int total = 0;
    foreach el in regions total += gems_owned(el);
    return total;
}

void auto_log(auto_total [string] totals, string source, int turns, int gems) {
    totals[source].turns += turns - my_adventures();
    totals[source].gems += all_gems() - gems;
}

// Repeat pile runs while they pay. Requirements learned in one round steer the next.
// Outside goals, piles have no gem targets: one pass takes every element.
void auto_piles(int floor, boolean second, int least, auto_total [string] totals) {
    boolean all = vein_gem() != 0;
    if (all && second) return;
    for round_number from 1 to 10 {
        clear(pile_targets);
        int [int] known;
        file_to_map(prefix() + "requirements.txt", known);
        int learned = count(known);
        int wanted = 0;
        int widest = 0;
        for el from 2 to 6 {
            int gap = all ? 99999 : auto_gap(el, second);
            if (!all) pile_targets[el] = gems_owned(el) + gap;
            wanted += ceil(gap / 40.0);
            widest = max(widest, ceil(gap / 60.0));
        }
        if (wanted == 0 || my_adventures() <= floor) break;
        int turns = my_adventures();
        int gems = all_gems();
        print("Auto: piles, up to " + min(wanted, turns - floor) + " adventures above " + floor + ".", "blue");
        run_piles("gems run all " + min(9999, wanted) + " reserve " + floor + " scan " + min(40, max(5, min(widest, turns - floor))) + " min " + least + " buffs potions", map_meta());
        auto_log(totals, "piles", turns, gems);
        // A round without pickups still helps when it measured piles out of reach.
        clear(known);
        file_to_map(prefix() + "requirements.txt", known);
        if (my_adventures() == turns && count(known) == learned) break;
    }
    clear(pile_targets);
}

// Return false when veins stop matching the map, so auto can end early.
// With all, mine until the reserve or until the map has no more veins of that element.
boolean auto_veins(int floor, int el, boolean second, auto_total [string] totals, boolean all) {
    while ((all || auto_gap(el, second) > 0) && my_adventures() > floor) {
        int turns = my_adventures();
        int gems = all_gems();
        int limit = all ? turns - floor : min(turns - floor, max(1, ceil(auto_gap(el, second) / 8.0)));
        print("Auto: " + regions[el] + " veins, up to " + limit + " adventures" + (all ? "" : ", short " + auto_gap(el, second)) + ".", "blue");
        harvest("farm veins " + floor + " " + limit + " " + regions[el], map_meta());
        auto_log(totals, "veins", turns, gems);
        if (harvest_state == "unverified") abort("Auto stopped: the last vein could not be verified.");
        if (harvest_state == "stale") return false;
        if (harvest_state != "limit" || my_adventures() == turns) return true;
    }
    return true;
}

boolean auto_bonanza(int floor, int region, auto_total [string] totals) {
    if (!can_collect() || my_adventures() <= floor) return false;
    int turns = my_adventures();
    int gems = all_gems();
    print("Auto: looking for a " + regions[region] + " bonanza.", "blue");
    update_veins(true, true, region);
    auto_log(totals, "bonanza", turns, gems);
    return my_adventures() < turns;
}

void auto_run(string command) {
    matcher size = create_matcher("^auto minpile(?: ([0-9]{1,3}))?$", command);
    if (find(size)) {
        if (group(size, 1) != "") set_property("doomboMinPile", group(size, 1));
        print("Smallest pile before diamond veins: " + min_pile() + " gems. 0 takes every pile first.");
        return;
    }
    matcher pick_gem = create_matcher("^auto veins(?: ([a-z]+))?$", command);
    if (find(pick_gem)) {
        string want = group(pick_gem, 1);
        if (want == "diamond" || want == "diamonds") want = "default";
        boolean known = want == "" || want == "goals";
        foreach el, name in regions if (name == want) known = true;
        if (!known) {
            print("doombo auto veins [default|hot|cold|stench|spooky|sleaze|goals]");
            return;
        }
        if (want != "") set_property("doomboVeinGem", want);
        print("Auto vein gem: " + vein_gem_name() + (vein_gem() == 0 ? ". Veins stop at each gem target." : ". Every vein adventure goes there until the map runs out."));
        return;
    }
    matcher args = create_matcher("^auto (?:(preview)(?: ([0-9]{1,5}))?|([0-9]{1,5})(?: max ([1-9][0-9]{0,4}))?)((?: nocombat| nopicks)*)$", command);
    if (!find(args)) {
        print("doombo auto preview [RESERVE] or doombo auto RESERVE [max ADVENTURES] [nocombat] [nopicks], or doombo auto minpile GEMS");
        return;
    }
    boolean fights = !contains_text(group(args, 5), "nocombat");
    boolean dig = !contains_text(group(args, 5), "nopicks");
    if (group(args, 1) == "preview") {
        auto_preview(to_int(group(args, 2)), fights, dig);
        return;
    }
    protect_rollover();
    if (!encounter_idle()) abort("Finish your encounter or check character state before auto.");
    int start = my_adventures();
    int floor = to_int(group(args, 3));
    if (group(args, 4) != "") floor = max(floor, start - to_int(group(args, 4)));
    if (start <= floor) { print("Already at reserve."); return; }
    if (!download_map(false)) print("Map not updated. Using the saved map.", "orange");
    map_meta();
    load_pile_list();
    auto_total [string] totals;
    boolean steady = true;
    boolean checkpointed = false;
    harvest_stale_limit = 12;
    try {
        if (dig) auto_picks();
        auto_bonanza(floor, 1, totals);
        // Keep one adventure for a bonanza until the end.
        int hold = can_collect() ? 1 : 0;
        int least = min_pile();
        foreach second in $booleans[false, true] auto_piles(floor + hold, second, least, totals);
        item tool = vein_tool();
        int gem = vein_gem();
        // Veins of the chosen gem (diamonds by default) until the reserve or the map runs
        // out, then whatever still beats elemental veins: the small piles.
        foreach elemental in $booleans[false, true] {
            if (!steady) break;
            if (elemental && least > 0)
                foreach second in $booleans[false, true] auto_piles(floor + hold, second, 0, totals);
            if (tool != $item[none] && equipped_amount(tool) == 0 && my_adventures() > floor + hold) {
                if (!cli_execute("checkpoint")) abort("Cannot save outfit.");
                checkpointed = true;
                if (equip($slot[weapon], tool)) print("Wearing " + tool + " for veins.");
            }
            if (!elemental) steady = gem == 0 ? auto_veins(floor + hold, 1, true, totals, false) : auto_veins(floor + hold, gem, true, totals, true);
            else foreach second in $booleans[false, true]
                for el from 2 to 6 if (steady) steady = auto_veins(floor + hold, el, second, totals, false);
            if (checkpointed) {
                checkpointed = false;
                if (!cli_execute("outfit checkpoint")) abort("Check outfit restoration.");
            }
        }
        if (!steady) print("Veins no longer match the map. Ending early without fights.", "orange");
        else if (my_adventures() > floor + hold) {
            if (!fights) print("Piles and veins are done. No fights requested.");
            else if (!burn_idle()) print("Overdrunk: no fights.", "orange");
            else {
                int turns = my_adventures();
                int gems = all_gems();
                print("Auto: fights in the farthest diamond room.", "blue");
                burn_turns("burn " + (floor + hold) + " default " + (turns - floor - hold) + " doombo", map_meta());
                auto_log(totals, "fights", turns, gems);
            }
        }
        if (hold > 0 && !auto_bonanza(floor, 1, totals)) {
            // No diamonds offered: take the gem with the largest gap.
            boolean [int] tried;
            for i from 2 to 6 {
                int best = 0;
                for el from 2 to 6 if (!(tried contains el) && (best == 0 || auto_gap(el, true) > auto_gap(best, true))) best = el;
                tried[best] = true;
                if (auto_bonanza(floor, best, totals) || !can_collect()) break;
            }
        }
    } finally {
        harvest_stale_limit = 4;
        clear(pile_targets);
        clear_pile_list();
        if (checkpointed && !cli_execute("outfit checkpoint")) print("Check outfit restoration.", "red");
        foreach source, t in totals if (t.turns > 0)
            print("Auto " + source + ": " + t.turns + " adventures, +" + t.gems + " gems, " + to_string(t.gems / to_float(t.turns), "%.1f") + " each.");
        print("Auto finished. Adventures " + start + " -> " + my_adventures() + ".");
        string gaps = "";
        foreach el in regions gaps += (gaps == "" ? "" : ", ") + regions[el] + " " + auto_gap(el, true);
        print("Still short: " + gaps + ".");
    }
}

void main(string command) {
    command = replace_all(create_matcher("\\s+", to_lower_case(command)), " ");
    command = replace_all(create_matcher("^ | $", command), "");
    if (command == "drops") { zone_drops(); return; }
    if (command == "auto" || starts_with(command, "auto ")) { auto_run(command); return; }
    if (command == "flip" || starts_with(command, "flip ")) { flip_command(command); return; }
    if (command == "map" || command == "map full") { download_map(command == "map full"); return; }
    if (command == "help") { help_doombo(); return; }
    if (command == "plan" || starts_with(command, "goal")) { plan(command); return; }
    if (command == "log" || command == "log 2") { session_report(command == "log" ? 1 : 2); return; }
    if (command == "") help_doombo();
    if (starts_with(command, "mine ")) {
        mine_run(command);
        return;
    }
    if (command == "mine") {
        print("Spend only with doombo mine run MAX_PICK_PRICE TOTAL_MEAT MAX_DIGS [jelly|toast] [REGION]");

        inspect_mine();
        return;
    }
    if (command == "update" || command == "check") {
        boolean pending = claim_status();
        offer_hint();
        if (command == "update" || pending) update_veins(pending, false, 0);
        return;
    }
    matcher bonanza = create_matcher("^bonanza( any)?( override)?$", command);
    if (find(bonanza)) {
        // The override covers this one collection. Every other command stays protected.
        if (group(bonanza, 2) == "") protect_rollover();
        else if (date_protected())
            print("Override: collecting costs one adventure and ends A Date With Tomorrow.", "orange");
        claim_status();
        if (can_collect()) update_veins(true, true, group(bonanza, 1) != "" ? 0 : 1);
        return;
    }
    if (command == "" || command == "status") { claim_status(); offer_hint(); }
    if (command == "rares") rare_inventory();
    if (command == "mimic") { mimic_report(); return; }
    if (command == "mimic donate") { mimic_donate(); return; }
    string [int] manifest;
    if (!file_to_map(prefix() + "current.txt", manifest) || manifest[0] == "") {
        if (starts_with(command, "sea ")) abort("Run doombo map before Sea burns.");
        print("No saved map. Run doombo map to download it.");
        return;
    }
    string [int] meta = split_string(manifest[0], ",");
    if (count(meta) != 4 || to_int(meta[2]) <= 0 || to_int(meta[2]) > 1333 * 1333) abort("Invalid map index. Run doombo map full.");
    int total = to_int(meta[2]);
    print("Saved " + meta[3] + " UTC. " + total + " map entries including dig sites.");
    if (command == "" || command == "status") return;
    if (command == "sea" || starts_with(command, "sea ")) { sea_burn(command, meta); return; }
    if (starts_with(command,"gems survey") || starts_with(command,"gems run") || starts_with(command,"gems preview")) { run_piles(command,meta); return; }
    if (starts_with(command, "gems inspect") || starts_with(command, "inspect ")) {
        scout(command, meta);
        return;
    }
    if (command == "farm" || starts_with(command, "farm ")) {
        harvest(command, meta);
        return;
    }
    if (command == "burn" || starts_with(command, "burn ")) {
        burn_turns(command, meta);
        return;
    }
    if (command == "bolds" || command == "gems" || starts_with(command, "gems ")) {
        gem_report(command, meta);
        return;
    }
    if (command == "piles" || starts_with(command, "piles ")) { piles(command, meta); return; }
    if (command == "locket") { locket_report(meta); return; }
    if (command == "bonanza list") command = "giant vein of gems";
    int [string] counts;
    room [int] rooms;
    int seen = 0;
    int matched = 0;
    for part from 0 to (total - 1) / 5000 {
        clear(rooms);
        if (!file_to_map(prefix() + meta[0] + "_" + part + ".txt", rooms)) abort("Missing map part. Run doombo map full.");
        seen += count(rooms);
        foreach id, r in rooms {
            counts[r.state] += 1;
            if (r.poi != "-") counts[r.poi] += 1;
            if (command == "scan") continue;
            if (command == "rares") {
                if (r.state != "fight" || !all_bold(r.code)) continue;
            } else if (!contains_text(to_lower_case(r.poi + " " + r.zone + " " + r.code + " " + r.state), command)) continue;
            matched += 1;
            if (matched <= 50) print((id % 1333 - 666) + "," + (id / 1333 - 666) + "  " + r.state + " " + r.code + " " + r.zone + "  " + r.poi);
        }
    }
    if (seen != total) abort("Map size mismatch. Run doombo map full.");
    if (command == "scan") {
        foreach label, n in counts print(label + "  " + n);
    } else print(matched + " matches, showing up to 50. Availability unverified.");
}







