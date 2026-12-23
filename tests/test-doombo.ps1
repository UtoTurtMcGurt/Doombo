param([Parameter(Mandatory=$true)][string]$Jar)
$ErrorActionPreference = 'Stop'
$jarPath = (Resolve-Path $Jar).Path
$source = Join-Path $PSScriptRoot '../scripts/doombo.ash'
$work = Join-Path ([IO.Path]::GetTempPath()) ("doombo-" + [guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $work | Out-Null
Push-Location $work
try {
    New-Item -ItemType Directory -Path scripts,data,sessions | Out-Null
    Copy-Item $source scripts/doombo.ash
    Copy-Item "$PSScriptRoot/doombo/Offline.java" .
    Copy-Item "$PSScriptRoot/doombo/familiars.ash" scripts/familiars.ash
    $script = Get-Content $source -Raw
    foreach ($fn in 'my_inebriety','visit_url','cli_execute','item_amount','my_meat','have_effect','use','buy','mall_price','can_interact','have_skill','equip','can_equip','equipped_item','my_hp','my_adventures','total_turns_played','get_inventory','last_monster','get_locket_monsters','current_round','run_combat','my_maxhp','my_mp','use_skill','closet_amount','storage_amount','cli_execute_output','put_shop','shop_amount','shop_price','have_shop','display_amount') {
        $script = $script -replace ("\b"+$fn+"\("),("sim_"+$fn+"(")
    }
    $script=$script.Replace('get_property("_lastCombatWon").to_boolean()', 'true').Replace('session_logs(', 'sim_session_logs(')
    $script=$script.Replace('handling_choice()', 'sim_handling_choice()').Replace('last_choice()', 'sim_last_choice()')
    $script=$script -replace '(?s)int pile_res\(int el\).*?(?=// Only these five Doombo)', ''
    $script=$script -replace '(?s)// LIVE-ONLY BEGIN.*?// LIVE-ONLY END', ''
    $script=$script -replace '(?s)void lower_pile_res\(string mode\).*?(?=void run_piles)', ''
    $shim=Get-Content "$PSScriptRoot/doombo/mock.inc" -Raw
    $script.Replace('string prefix()', $shim + "`nstring prefix()") | Set-Content scripts/test.ash -Encoding ascii
    $prefix='data/doombo26_freedumb'
    $rows=@(
        '34330 dig - 0 Next_to_The_Cold_Quarry -'
        '34331 dig - 0 Next_to_The_Cold_Quarry -'
        '888445 fight fre 3 The_Cold_Quarry Gem_Vein'
        '888446 fight fer 1 The_First_Restaurant Meat_Mound'
        '888447 fight fer 3 The_Cold_Quarry -'
        '888448 fight fee 5 The_Spooky_Quarry Gem_Vein'
        '888449 fight fre 6 The_Sleaze_Quarry -'
        '1610170 fight mpa 3 The_Mid-Winter_Permafrost_Abattoir Pile_of_Cold_Gems'
        '1606171 fight ngj 3 The_Nippy_Glacier_Jail -'
        '899115 fight qzz 4 The_Stinky_Vault -'
        '1155344 fight erf 3 The_Frozen_Vault -'
        '895128 fight zzz 2 The_Hot_Vault -'
        '895129 dig - 0 Next_to_The_Hot_Vault -'
        '895130 dig - 0 Next_to_The_Hot_Vault -'
        '896462 dig - 0 Next_to_The_Hot_Vault -'
        '888544 fight icy 3 The_Chilly_Igloo Pile_of_Cold_Gems'
        '888644 fight hot 2 The_Hot_Igloo Pile_of_Hot_Gems'
        '888744 fight ice 3 The_Icy_Igloo Pile_of_Cold_Gems'
        '888844 fight bad 5 The_Wrong_Igloo Pile_of_Spooky_Gems'
        '888944 fight gas 4 The_Stinky_Igloo Pile_of_Stench_Gems'
        '888594 fight icy 3 The_Collected_Igloo Pile_of_Cold_Gems'
        '888595 fight fre 3 The_Cold_Quarry Gem_Vein'
    )
    # Bonanza veins from the mocked feed: 12,0 is a far(ther) diamond room, 11,0 a nearer hot room.
    $rows += '888456 fight dvq 1 The_Default_Vault -'
    # 60,0 is a diamond vein from an older batch than 11,0.
    $rows += '888504 fight dvq 1 The_Default_Vault -'
    # Diamond gem veins 70,0 to 84,0.
    888514..888528 | ForEach-Object { $rows += "$_ fight dvq 1 The_Default_Vault Gem_Vein" }
    $rows += '888455 fight hrq 2 The_Hot_Quarry -'
    888450..888459 | Where-Object { $_ -notin 888455,888456 } | ForEach-Object { $rows += "$_ dig - 0 Next_to_The_Cold_Quarry -" }
    $rows.Replace(' ',"`t").Replace('_',' ') | Set-Content "${prefix}_b_0.txt" -Encoding ascii
    "0`tb,1,$($rows.Count),fixture" | Set-Content "${prefix}_current.txt" -Encoding ascii
    "-1`t100`n888504`t99" | Set-Content "${prefix}_veins.txt" -Encoding ascii
    # c2t_megg's unlocked list: unholy diver and Anti-Angel (A) are at 100 donations.
    "745`n2554" | Set-Content "data/c2t_megg_maxlist.txt" -Encoding ascii
    # Collected on an earlier day: once-ever POIs must never be visited again.
    "888594`t20261201 3 8 16" | Set-Content "${prefix}_piles.txt" -Encoding ascii
    "888595`t20261201/800" | Set-Content "${prefix}_harvest.txt" -Encoding ascii
    $tests=[ordered]@{
        'update'='2 new candidates'
        'bonanza'='Collected 1,000 Hell emerald'
        'status'='Already claimed this ascension'
        'check'='BLOCKED - the daily bonanza limit is active'
        'offer:update'='Run doombo bonanza to collect.'
        'offer:status'='Run doombo bonanza to collect.'
        'offer+date:update'='Run doombo bonanza override to collect.'
        'offer+date+morning:update'='Run doombo bonanza to collect.'
        'offer+date:bonanza'='Protecting A Date With Tomorrow'
        'offer+date:bonanza override'='Collected 1,000 Hell emerald at 60,0'
        'later:bonanza'='No known diamond vein. Nothing collected.'
        'later+date:bonanza any'='Protecting A Date With Tomorrow'
        'later+date:bonanza any override'='Collected 1,000 Hell emerald at 11,0'
        'offer:bonanza override'='Already claimed this ascension today'
        'date:burn 50 cold 1'='Protecting A Date With Tomorrow'
        # A date from before rollover is free to spend. Anything unproven stays protected.
        'date+morning:burn 50 cold 1'='Burn: 1 confirmed fights'
        'date+new:burn 50 cold 1'='Protecting A Date With Tomorrow'
        'date+ate:burn 50 cold 1'='Protecting A Date With Tomorrow'
        'date+restart:burn 50 cold 1'='Protecting A Date With Tomorrow'
        'date+nolog:burn 50 cold 1'='Protecting A Date With Tomorrow'
        'morning:burn 50 cold 1'='Burn: 1 confirmed fights'
        'date:plan'='Rollover protected.'
        'date+morning:plan'='left over from before rollover'
        'gems inspect 573,541'='No choice submitted. Adventures 579 -> 579'
        'gems inspect 573,538'='573,538 The Nippy Glacier Jail: pile collected '
        'inspect 3,0'='3,0: no point of interest in the saved map'
        'burn 578 rotate 4 all'='seal tooth +1'
        'burn 50 cold 2 doombo zone quarry'='infernal chisel +2'
        'burn 50 balance 1 gems'='gems totals: Hell sapphire +2'
        'burn 50 goals 2 quiet'='Burn: 2 confirmed fights'
        'plan'='default Hell diamond: 0/11, short 11. Shop: '
        'stored:plan'='default Hell diamond: 10/11, short 1 (inventory 0, closet 3, storage 7).'
        'gems'='Cold: 4 all-bold rooms, try 300,200'
        'lowhp:burn 50 cold 1'='Burn: 1 confirmed fights'
        'burn 579 cold 1'='Already at reserve'
        'sea rotate doombo turns=2'='Burn: 2 confirmed fights. Adventures 579 -> 577'
        'sea turns=0'='Saved fixture'
        'farm veins 50 1 cold'='1 confirmed visits, +5 gems'
        'farm veins 50 2 cold'='0 confirmed visits, +0 gems'
        'farm veins 50 1 spooky'='0 confirmed visits, +0 gems'
        'drunk:farm meat 50 1'='1 confirmed visits, +1000 Meat'
        'mine run 799999 2000000 2'='0 confirmed digs, 0 picks bought'
        'mine run 800000 800000 1'='Unverified dig. Stopping'
        'mine run 2000000 1680000 5 cold'='1 confirmed digs, 1 picks bought, 800000 Meat charged'
        'mine run 2000000 6000000 6'='3 confirmed digs, 3 picks bought'
        'mine cap 10'='Daily paid pick cap: 10'
        'mine run 2000000 9000000 3 hot adjacent'='Cluster follow-up at 20,6 after rare at 20,5.'
        'gems survey all scan 4'='Survey complete. Outfit restored. No pickups. Adventures 579 -> 579'
        'gems preview all scan 4'='Best 100,0 requires 51'
        'gems run cold 1 reserve 579'='Already at adventure reserve'
        'gems run all 5 min 103'='No targets'
        'drunk:gems run cold 1'='100,0 +102 Hell sapphire'
        'gems run all 3 each 1'='Piles: 2 confirmed'
        'gems run cold 2'='No targets'
        'gems run stench 1'='No targets'
        'gems preview stench potions'='Best 500,0 requires 51'
        'gems run stench 1 potions'='Hell emerald +102'
        'drunk:burn 50 cold 1'='Stopped for encounter, rollover or character state'
        'locket'='Registered 24/26'
        'locket:burn 50 cold 1 doombo'='Locket stored: F Fleshpile'
        'locket:locket'='Registered 25/26'
        'locket:burn 50 cold 1 gems'='Burn: 1 confirmed fights'
        'locket:burn 50 locket 3 doombo'='Locket stored: Q Quisling Souls'
        'locket:burn 49 locket'='All 26 labyrinth demons are registered.'
        'mimic'='Chest Mimic: not owned.'
        'burn 50 cold 1 mimic'='No Chest Mimic.'
        'mimic:burn 50 cold 2 doombo mimic'='Mimic eggs laid: 2. Familiar: none.'
        'mimic:mimic'='Today: 6/11 eggs made, 0/3 donated.'
        'mimic:mimic donate'='Mimic donations: '
        'mimic:burn 50 cold 1 gems mimic'='Mimic eggs laid: 1.'
        'mimic:burn 50 cold 1 quiet mimic'='Mimic eggs laid: 0.'
        'mimic+noop:mimic donate'='Unverified donation of F Fleshpile'
        'mimic+again:mimic donate'='Mimic donations: '
        'mimic donate'='No Chest Mimic.'
        'reset:auto preview 100'='Estimates only. Nothing spent, equipped or cast.'
        'books:auto preview 100'='first step 100, then 10100.'
        'used:auto preview 100'='first step 100, then 10100.'
        'reset+steady+books:auto 100 max 6'='300,0 +60 Hell sapphire'
        'reset:auto'='doombo auto preview [RESERVE]'
        'auto 579'='Already at reserve.'
        'date:auto 100'='Protecting A Date With Tomorrow'
        'date+morning:auto 0 max 1 nocombat nopicks'='Auto finished. Adventures 579 -> 578.'
        'auto 100 max 1'='Auto piles: 1 adventures, +102 gems'
        'auto 100'='Veins no longer match the map. Ending early without fights.'
        'reset+steady+tool:auto 100 max 30'='Auto fights: '
        'auto 100 max 3 nocombat'='No fights requested.'
        'drunk:auto 100 max 3'='Overdrunk: no fights.'
        'auto 100 max 3'='Auto fights: 3 adventures'
        'reset+offer:auto 100 max 2'='Collected 1,000 Hell emerald at 12,0'
        'later:auto 100 max 1'='Collected 1,000 Hell emerald at 60,0'
        'last:auto 100 max 2 nocombat'='Collected 1,000 Hell emerald at 11,0'
        # Pickaxes in auto: hot walls are farthest out, and 20,5 hides a windfall.
        'fresh:auto preview 100'='Pickaxes: 0 owned, 0/3 bought this leg. Can buy 3 for about 2,640,200 Meat.'
        # A coupon that can't be bought: the first pick uses the one already held.
        'fresh+decree+soldout:auto 100 max 1 nocombat'='Auto pickaxes: 3 digs, 3 bought, 2697000 Meat spent.'
        'fresh+decree+nocoupon:auto 100 max 1 nocombat'='Auto pickaxes: 2 digs, 2 bought, 1790000 Meat spent.'
        'fresh+decree+dear:auto 100 max 1 nocombat'='Auto pickaxes: 2 digs, 2 bought, 1790000 Meat spent.'
        'fresh+decree+late:auto 100 max 1 nocombat'='Auto pickaxes: 3 digs, 3 bought, 2640200 Meat spent.'
        'fresh+decree+lost:auto 100 max 1 nocombat'='Unexpected Meat change without post-holiday sale coupon.'
        'fresh+decree:auto 100 max 1 nocombat'='Auto pickaxes: 3 digs, 3 bought, 2640200 Meat spent.'
        'decree:auto 100 max 1 nocombat'='Pickaxes: 0 owned, 3/3 bought this leg. Can buy 0'
        'offer:auto preview 100'='0/3 bought this leg. Can buy 3'
        'mine cap 4'='Daily paid pick cap: 4'
        'offer:auto preview 101'='The daily cap of 4 picks limits this leg.'
        'fresh+one:auto preview 100'='1/3 bought this leg. Can buy 2 for about 1,840,100 Meat. Spent this leg: about 900,000'
        'fresh+two:auto preview 100'='The next pick would pass a Meat limit.'
        'fresh:auto 100 max 1 nocombat'='Pickaxe windfall! Digging stopped with 11 picks in hand.'
        'fresh+hoard:auto 100 max 1 nocombat'='Auto leaves them alone.'
        'fresh+find:auto 100 max 1 nocombat'='Proclamation found. Choosing new walls.'
        'fresh+shut:auto 100 max 1 nocombat'='no picks will be bought.'
        'fresh+stuck:auto 100 max 1 nocombat'='Unverified dig. Stopping.'
        'fresh:auto 100 max 1 nocombat nopicks'='Auto finished. Adventures 579 ->'
        'mine proclaimed hot, cold stench spooky sleaze'='already had: hot  cold stench spooky sleaze'
        'fresh:auto 100 max 2 nocombat'='No walls to dig there.'
        'mine proclaimed none'='already had: none'
        'mine proclaimed lava'='doombo mine proclaimed hot cold'
        # The public pile list and the smallest pile size.
        'auto minpile'='Smallest pile before diamond veins: 20 gems.'
        # The vein gem: diamonds past every target by default, goals stops at targets.
        'auto veins'='Auto vein gem: default. Every vein adventure goes there'
        'reset+steady+rich:auto 100 max 6 nocombat'='Auto: default veins, up to 2 adventures.'
        'reset+rich:auto preview 100'='(doombo auto veins).'
        'auto veins ruby'='doombo auto veins [default|hot|cold|stench|spooky|sleaze|goals]'
        'auto veins goals'='Auto vein gem: goals. Veins stop at each gem target.'
        'goals+reset+steady+rich:auto 100 max 6 nocombat'='Auto finished.'
        # Pile targets: these run under goals.
        'reset+forget+list:auto preview 100 nopicks'='Public pile list: 8 piles, 2 unusable rows ignored.'
        'reset+forget+list+steady:auto 100 max 8 nocombat nopicks'='Auto piles: 4 adventures'
        'reset+forget+list+part:auto 100 max 3 nocombat nopicks'='200,0 +90 Hell ruby'
        'reset+forget+deep+list+steady:auto 100 max 8 nocombat nopicks'='Skipped 100,0. It needs 60 resistance, not 51.'
        'reset+forget+badlist:auto 100 max 2 nocombat nopicks'='Public pile list unavailable. Scanning for piles instead.'
        'reset+forget:auto preview 100 nopicks'='Public pile list unavailable.'
        'auto minpile 61'='Smallest pile before diamond veins: 61 gems.'
        'reset+forget+list:auto preview 100'='Small piles cold: 1 adventures for about 60'
        'reset+forget+list+steady:auto 100 max 25 nocombat nopicks'='300,0 +60 Hell sapphire'
        'reset+forget+steady:auto 100 max 25 nocombat nopicks'='300,0 +60 Hell sapphire'
        'auto minpile 1000'='doombo auto minpile GEMS'
        'auto minpile 20'='Smallest pile before diamond veins: 20 gems.'
        # Back to diamonds: piles ignore gem targets, so every element with gems in stock still gets its piles.
        'auto veins diamonds'='Auto vein gem: default.'
        'list+reset+forget+rich:auto preview 100 nopicks'='Pile supply cold: about 162 gems in 2 piles. 1 need more than 51 resistance.'
        'list+reset+forget+steady+rich:auto 100 max 8 nocombat nopicks'='Auto piles: 4 adventures'
        # The last 100 gems of a vein count, and auto carries on. No gems still stops,
        # and the next auto skips the bonanza. This blocks bonanzas for the day, so it stays late.
        'reset+offer+lastgems:auto 100 max 2'='Collected 100 Hell emerald at 12,0'
        'reset+offer+nogems:auto 100 max 2'='Unverified result at 12,0. No retry today. Check the session log. Something else happened'
        'offer:auto 100 max 1 nocombat nopicks'='Auto finished. Adventures 579 -> 578.'
        # Resistance familiars at 20 pounds: parrot +1, prophet +2, Souls +3. newsouls
        # are owned, but KoLmafia has no resistances for them, so they come before souls.
        'familiars none'='SPEC stench res, -tie = 0'
        'familiars parrot'='SPEC stench res, -tie, switch Exotic Parrot = 1'
        'familiars parrot prophet'='SPEC stench res, -tie, switch Exotic Parrot, switch Gross Prophet = 2'
        'familiars parrot newsouls'='SPEC stench res, -tie, switch Exotic Parrot = 1'
        'familiars parrot prophet souls'='SPEC stench res, -tie, switch Exotic Parrot, switch Gross Prophet, switch Flash-Frozen Soul, switch Lard-Bound Soul = 3'
        'familiars souls'='SPEC cold res, -tie, switch Flame-Broiled Soul, switch Oblivion-Haunted Soul = 3'
        # Flip: picks cost 800,000 + 80,000 a tier with a coupon (100 from the mall after
        # the held one). Others sell at 1,875,000, so a pick needs to cost 1,774,999 or less.
        'fresh:flip preview'='5 picks for about 4,800,400 Meat, about 4,574,595 profit'
        'fresh:flip preview 20'='Pick 14 would cost 1,840,100 Meat, leaving less than 100,000 profit.'
        'fresh+nomall:flip preview'='No pickaxes in other mall stores'
        'fresh:flip 3'='Flip: bought 3 pick(s) for 2,640,200 Meat, listed 2. Store holds 2 at 1,874,999 Meat. Holding 1.'
        'fresh+display+falling:flip 3'='Flip: bought 1 pick(s) for 800,000 Meat, listed 1. Store holds 1 at 900,000 Meat. Holding 0.'
        'fresh+lowmall:flip 3'='Nothing worth flipping.'
        'fresh+poor:flip 3'='Meat is low'
        'fresh+shut:flip 3'='Cannot verify Uncle P''s price'
        'fresh+noshop:flip 3'='You need a mall store'
        'flip keep 2'='Keeping 2 pick(s) out of flips.'
        'display:flip preview 1'='Kept in inventory: 1.'
        'flip keep 1'='Keeping 1 pick(s) out of flips.'
        'flip 3 now'='doombo flip preview [PICKS]'
        # These replace the fixture map, so they stay last.
        'feed:map full'='The download disagrees with the saved map.'
        'nomap:map full'=' UTC: 5 rooms, 2 walls, 7 rows in 2 page(s).'
        'scan'='Pile of Cold Gems  1'
        'feed:map'=' UTC: 6 rooms, 2 walls, 1 rows in 1 page(s).'
        'giant'='102,100'
        'feed+again:map'='Keeping the saved map'
        'dig'='2 matches'
    }
    $commands = @($tests.Keys)
    $lines = java -cp $jarPath Offline.java @commands
    if ($LASTEXITCODE -ne 0) { throw "KoLmafia validation failed. $lines" }
    $results=@{}
    foreach($line in $lines) {
        if ($line.StartsWith('TEST ')) { $key=$line.Substring(5) }
        elseif ($key) { $results[$key]+="$line`n" }
    }
    foreach ($key in $commands) {
        $out=[string]$results[$key]
        if (!$out.Contains($tests[$key]) -or $out.Replace('Unexpected Meat change without post-holiday', '') -match 'Unexpected|Stack trace|Exception|neverprintthis' -or
            ($key -eq 'goals+reset+steady+rich:auto 100 max 6 nocombat' -and $out.Contains('Auto: default veins')) -or
            ($key -eq 'list+reset+forget+rich:auto preview 100 nopicks' -and ($out -match '(Pile supply|Piles) [a-z]+:[^\r\n]*needed' -or !$out.Contains('Piles cold: 2 adventures for about 162 gems.'))) -or
            ($key -eq 'list+reset+forget+steady+rich:auto 100 max 8 nocombat nopicks' -and (!$out.Contains('200,0 +90 Hell ruby') -or !$out.Contains('500,0 +102 Hell emerald') -or $out.IndexOf('300,0 +60') -gt $out.IndexOf('Gem Vein 70,0'))) -or
            ($key -eq 'update' -and ($out.IndexOf('NEW 12,0  batch 101  diamond') -lt 0 -or $out.IndexOf('NEW 12,0') -gt $out.IndexOf('NEW 11,0  batch 101  hot'))) -or
            ($key -match 'date.morning' -and ([regex]::Matches($out,'left over from before rollover').Count -ne 1 -or $out -cmatch 'Protecting|Rollover protected|override')) -or
            ($key -notmatch 'date.morning' -and $out.Contains('left over from before')) -or
            ($key -match '^date.(new|ate|restart|nolog)' -and $out.Contains('confirmed')) -or
            ($key -match '^offer:(update|status)$' -and $out.Contains('Run doombo bonanza override')) -or
            ($key -notmatch 'reset.offer|^later:auto|^last:auto' -and $key -notin 'bonanza','offer+date:bonanza override','later+date:bonanza any override' -and $out -match '(?m)Collected 1,000') -or
            ($key -match ':?auto' -and $key -notmatch 'preview' -and $out -match 'Adventures 579 -> [0-9]{1,2}\b') -or
            ($key -match 'auto preview' -and $out.Contains('confirmed')) -or
            ($key -match 'forget' -and [regex]::Matches($out,'PILE LIST DOWNLOAD').Count -ne 1) -or
            ($key -match '^gems' -and $out.Contains('PILE LIST')) -or
            ($key -match 'forget.list:auto preview' -and (!$out.Contains('1 listed piles are not on your saved map yet.') -or !$out.Contains('1 need more than 51 resistance.') -or $out -notmatch 'Pile supply cold: .* Short [0-9]+' -or $out.Contains('guesses'))) -or
            ($key -match 'forget.list.steady' -and ($out.Contains('LOWERED') -or [regex]::Matches($out,'Skipped 400,0').Count -ne 1 -or $out -match 'checked [1-9]' -or $out -notmatch '100,0 \+102' -or $out -notmatch '200,0 \+90' -or $out -notmatch '500,0 \+102')) -or
            ($key -match 'forget.*max 25' -and ($out.IndexOf('300,0 +60') -lt $out.LastIndexOf('Gem Vein 84,0') -or $out.IndexOf('100,0 +102') -gt $out.IndexOf('Gem Vein 7'))) -or
            ($key -match 'deep' -and ([regex]::Matches($out,'Skipped 100,0').Count -ne 1 -or !$out.Contains('300,0 +60'))) -or
            ($key -match 'part:' -and (!$out.Contains('LOWERED') -or !$out.Contains('hot at 1 resistance checked 1/1') -or !$out.Contains('cold at 1 resistance checked 0/'))) -or
            ($key -match 'badlist' -and ($out -notmatch 'checked [1-9]' -or !$out.Contains('Auto piles: 2 adventures'))) -or
            ($key -eq 'reset:auto preview 100' -and (!$out.Contains('first step 1100, then 11100') -or !$out.Contains('Veins default: 15 adventures'))) -or
            ($key -match 'steady.books' -and ($out.IndexOf('Gem Vein 7') -lt $out.IndexOf('300,0 +60') -or !$out.Contains('Auto veins: 2 adventures'))) -or
            ($key -match 'auto preview' -and $out.IndexOf('Veins ') -lt $out.LastIndexOf('Piles ')) -or
            ($key -match 'nocombat' -and $key -match '^(fresh|decree)' -and !$out.Contains('Auto finished.')) -or
            ($key -match 'preview|nopicks' -and $out -match 'Excavating|Next pick:') -or
            ($key -eq 'fresh+decree:auto 100 max 1 nocombat' -and (!$out.Contains('Excavating 15,0') -or $out.Contains('Excavating 2'))) -or
            ($key -match 'soldout:' -and ([regex]::Matches($out,'COUPON BUY').Count -ne 3 -or !$out.Contains('Trying again at 28500.'))) -or
            ($key -match 'nocoupon:' -and ([regex]::Matches($out,'COUPON BUY').Count -ne 4 -or !$out.Contains('Next pick: 1080000 Meat'))) -or
            ($key -match 'dear:' -and ([regex]::Matches($out,'COUPON BUY').Count -ne 1 -or !$out.Contains('Pricing the pick without one.'))) -or
            ($key -match 'soldout:|nocoupon:|dear:' -and ($out.IndexOf('COUPON BUY') -lt $out.IndexOf('Dig 1 at') -or !$out.Contains('looking for a default bonanza'))) -or
            ($key -match 'lost:' -and ($out.Contains('looking for a default bonanza') -or !$out.Contains('Adventures 579 -> 579.') -or [regex]::Matches($out,'Excavating').Count -ne 1 -or [regex]::Matches($out,'COUPON BUY').Count -ne 1)) -or
            ($key -eq 'decree:auto 100 max 1 nocombat' -and $out.Contains('Excavating')) -or
            ($key -eq 'fresh:auto 100 max 1 nocombat' -and ([regex]::Matches($out,'Excavating').Count -ne 3 -or $out.IndexOf('Excavating 21,5') -gt $out.IndexOf('Excavating 20,6'))) -or
            ($key -match 'find:' -and (!$out.Contains('Excavating 21,5') -or !$out.Contains('Excavating 15,0') -or [regex]::Matches($out,'Excavating').Count -ne 3)) -or
            ($key -match 'shut:|hoard:|^fresh:auto 100 max 2' -and $out.Contains('Excavating')) -or
            ($key -match 'stuck:' -and [regex]::Matches($out,'Excavating').Count -ne 1) -or
            ($key -match '^fresh' -and $out -match 'jelly|toast|donat(e|ed) ') -or
            ($key -eq 'auto 100 max 1' -and !$out.Contains('Adventures 579 -> 578')) -or
            ($key -eq 'auto 100' -and ($out.Contains('Auto: fights') -or !$out.Contains('Map not updated. Using the saved map.'))) -or
            ($key -match 'steady.tool' -and (!$out.Contains('Wearing 7-Foot Dwarven mattock') -or !$out.Contains('Adventures 579 -> 549') -or !$out.Contains('Auto veins: 16 adventures, +80 gems'))) -or
            ($key -eq 'plan' -and !$out.Contains('torment jacks (1), deviled ham (10)')) -or
            ($key -eq 'plan' -and $out -notmatch 'Grimoire[^,]* \(1,000\)') -or
            ($key -eq 'stored:plan' -and $out.Contains('Largest gap: default')) -or
            ($key -eq 'gems inspect 573,538' -and !$out.Contains(', +102 gems. Nothing to inspect.')) -or
            ($key -eq 'gems inspect 573,541' -and (!$out.Contains('Live requirement 52.') -or !$out.Contains('Estimated yield 104'))) -or
            ($key -notmatch '^locket:' -and $out.Contains('Wearing Combat Lover')) -or
            ($key -eq 'locket' -and (!$out.Contains('not owned') -or !$out.Contains('Missing Q Quisling Souls: nearest 7,8'))) -or
            ($key -eq 'locket:burn 50 cold 1 doombo' -and (!$out.Contains('Wearing Combat Lover''s locket for F Fleshpile.') -or !$out.Contains('Gear restored after locket fights.'))) -or
            ($key -eq 'locket:locket' -and (!$out.Contains('Missing Q Quisling Souls') -or $out.Contains('Missing F'))) -or
            ($key -eq 'locket:burn 50 cold 1 gems' -and $out.Contains('Wearing')) -or
            ($key -eq 'locket:burn 50 locket 3 doombo' -and (!$out.Contains('Burn: 1 confirmed fights') -or !$out.Contains('No saved room covers the remaining demons.'))) -or
            ($key -match '^burn 50 cold 2 doombo zone quarry$' -and !$out.Contains('cold 3/3 bold at 151,0')) -or
            ($key -eq 'burn 578 rotate 4 all' -and !$out.Contains('cold 3/3 bold at 300,200')) -or
            ($key -match 'adjacent' -and (!$out.Contains('Dig 2 at 20,6') -or !$out.Contains('Dig 3 at 21,5'))) -or
            ($key -match '^mine run' -and $key -notmatch 'adjacent' -and $out.Contains('Cluster')) -or
            ($key -notmatch 'mimic' -and $out.Contains('Mimic egg')) -or
            ($key -eq 'mimic' -and (!$out.Contains('Labyrinth eggs held: 1-Horned Demon x4.') -or !$out.Contains('Unlocked at the bank: 1/27 labyrinth demons: A Anti-Angel'))) -or
            ($key -eq 'mimic:burn 50 cold 2 doombo mimic' -and (!$out.Contains('Mimic egg: F Fleshpile (now holding 1).') -or !$out.Contains('Mimic egg: F Fleshpile (now holding 2).'))) -or
            ($key -eq 'mimic:mimic' -and !$out.Contains('F Fleshpile x2, 1-Horned Demon x4')) -or
            ($key -eq 'mimic:mimic donate' -and (!$out.Contains('Donated 2 F Fleshpile eggs.') -or !(
                ($out.Contains('Skipping 1-Horned Demon: KoLmafia doesn''t know monster 2580') -and $out.Contains('Mimic donations: 2 this run, 2/3 today.')) -or
                ($out.Contains('Donated 1 1-Horned Demon egg.') -and $out.Contains('Mimic donations: 3 this run, 3/3 today.'))))) -or
            ($key -eq 'mimic+again:mimic donate' -and (!$out.Contains('Skipping F Fleshpile: an unverified donation is pending') -or $out -notmatch 'Mimic donations: (0 this run, 2|1 this run, 3)/3 today')) -or
            ($key -eq 'mine run 2000000 6000000 6' -and !$out.Contains('Somebody already broke through there')) -or
            ($key -match '^gems preview' -and !$out.Contains('Preview only')) -or
            ($key -match '^gems survey' -and (!$out.Contains('#1 cold 100,0 requires 51') -or !$out.Contains('Measured hot 200,0 requires 45'))) -or
            ($key -match 'each 1' -and (!$out.Contains('Hell ruby +90') -or !$out.Contains('Hell sapphire +60'))) -or
            ($key -match '1680000' -and (!$out.Contains('already open') -or !$out.Contains('Dig 1 at 8,0'))) -or
            ($key -match '^familiars' -and ([regex]::Matches($out,'(?m)^SPEC ').Count -ne 5 -or !$out.Contains('ACTIVE none false') -or $out -match 'ACTIVE (?!none).* false' -or $out -match 'Unknown familiar')) -or
            ($key -match '^familiars' -and [regex]::Matches($out,"doesn't know its resistances").Count -ne $(if ($key -match 'newsouls') {5} else {0})) -or
            ($key -match '^familiars' -and [regex]::Matches($out,'(?m)^ACTIVE (?!none).* true').Count -ne @{'none'=0;'parrot'=1;'parrot prophet'=2;'parrot newsouls'=6;'parrot prophet souls'=7;'souls'=5}[$key.Substring(10)]) -or
            ($key -eq 'familiars parrot prophet' -and (!$out.Contains('SPEC cold res, -tie, switch Exotic Parrot = 1') -or !$out.Contains('switch Gross Prophet = 2'))) -or
            ($key -match '^familiars.* souls' -and [regex]::Matches($out,'(?m)^SPEC .* = 3\r?$').Count -ne 5) -or
            ($key -match 'lastgems' -and (!$out.Contains('Auto: piles') -or !$out.Contains('Adventures 579 -> 577.'))) -or
            ($key -match 'nogems' -and ($out.Contains('Auto: piles') -or $out.Contains('Collected'))) -or
            ($key -match 'flip preview' -and ($out -cmatch 'Next pick|Listed [0-9]|Flip: bought' -or !$out.Contains('Preview only'))) -or
            ($key -eq 'fresh:flip preview' -and (!$out.Contains('Pick 1: 800,000 Meat (held coupon), about 1,074,999 profit.') -or !$out.Contains('Pick 5: 1,120,100 Meat (coupon 100)') -or $out.Contains('Pick 6:') -or !$out.Contains('The first 1 pick(s) bought stay in inventory'))) -or
            ($key -eq 'fresh:flip 3' -and ([regex]::Matches($out,'Listed 1 pick').Count -ne 2 -or $out -match 'Store holds 2 at (?!1,874,999)')) -or
            ($key -match 'falling' -and (!$out.Contains('Listing at cost plus margin') -or !$out.Contains('more than the 749,999 a flip allows'))) -or
            ($key -match ':flip' -and $key -notmatch 'flip 3$' -and $out.Contains('Flip: bought ')) -or
            ($key -match 'lowmall|poor|shut|noshop|nomall' -and $out.Contains('Next pick: ')) -or
            ($key -match ' doombo| gems$' -and $out.Contains('seal tooth')) -or
            ($key -match ' gems$' -and $out.Contains('infernal chisel'))) { throw "$key failed. $out" }
        Write-Output "PASS $key"
    }
} finally {
    Pop-Location
    # The isolated data and test scripts are left under the OS temp folder.
    Write-Output "Fixtures in $work"
}
