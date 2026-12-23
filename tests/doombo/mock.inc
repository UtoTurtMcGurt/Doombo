int used=0;
int gems=get_property("simRich")=="true" ? 20000 : 0;
int rubies=get_property("simRich")=="true" ? 20000 : 0;
int diamonds=get_property("simRich")=="true" ? 20000 : 0;
string last_poi="";
int emeralds=get_property("simRich")=="true" ? 20000 : 0;
int oil=1;
int oil_bonus=0;
int wearing=0;
void lower_pile_res(string mode){print("LOWERED");wearing=-1;}
int pending_el=0;
int reward=0;
int pile_res(int el){return wearing==el ? (el==4?42+oil_bonus:51) : 1;}
int pile_projection(int el){return el==4?42:51;}
void pile_equip(int el){wearing=el;}
boolean sim_handling_choice(){return pending_el!=0;}
int sim_last_choice(){return pending_el==0?0:1652;}
int sim_my_adventures(){return 579-used;}
int sim_total_turns_played(){return used;}
// lowhp: flag starts at 1,000 of 10,000 HP; each Cannelloni Cocoon heals 1,000.
int sim_my_hp(){return get_property("simHp")=="" ? 99999 : to_int(get_property("simHp"));}
int sim_my_maxhp(){return get_property("simHp")=="" ? my_maxhp() : 10000;}
int sim_my_mp(){return get_property("simHp")=="" ? my_mp() : 99999;}
boolean sim_use_skill(int n, skill s){
 if(get_property("simHp")=="" || s!=$skill[Cannelloni Cocoon])return use_skill(n,s);
 set_property("simHp",to_string(min(10000,sim_my_hp()+1000*n)));
 return true;
}
int sim_my_inebriety(){return get_property("simOverdrunk")=="true" ? inebriety_limit()+1 : 0;}
int [item] sim_get_inventory(){
 int [item] stock;
 stock[to_item(12416)]=diamonds;
 stock[to_item(12418)]=gems;
 stock[to_item(12480)]=used;
 stock[$item[seal tooth]]=used;
 return stock;
}
// poor: too little Meat to flip a pick.
int cash=get_property("simPoor")=="true" ? 1500000 : 20000000;
int picks=0;
int shards=0;
int bought=0;
int tickets=1;
boolean black=false;
item worn=$item[none];
string held_eggs(int add, int take, int id){
 // Rewrites mimicEggMonsters with one egg added to (or eggs taken from) monster id.
 int [int] held;
 foreach i,part in split_string(get_property("mimicEggMonsters"),","){
   matcher m=create_matcher("^([0-9]+):([0-9]+)$",part);
   if(find(m))held[to_int(group(m,1))]=to_int(group(m,2));
 }
 held[id]+=add-take;
 string out="";
 foreach k,n in held if(n>0)out+=(out==""?"":",")+k+":"+n;
 set_property("mimicEggMonsters",out);
 return out;
}
boolean sim_cli_execute(string cmd){
 matcher d=create_matcher("^c2t_megg donate \\[([0-9]+)\\]$",cmd);
 if(find(d)){
   if(get_property("simNoop")=="true")return true;
   int id=to_int(group(d,1));
   matcher m=create_matcher("(?:^|,)"+id+":([0-9]+)",get_property("mimicEggMonsters"));
   int have=find(m)?to_int(group(m,1)):0;
   int n=min(have,3-to_int(get_property("_mimicEggsDonated")));
   held_eggs(0,n,id);
   set_property("_mimicEggsDonated",to_int(get_property("_mimicEggsDonated"))+n);
 }
 return true;
}
familiar fam=$familiar[none];
boolean mimic_owned(){return get_property("simMimic")=="true";}
int mimic_exp(){return to_int(get_property("simMimicExp"));}
familiar active_familiar(){return fam;}
boolean switch_familiar(familiar f){fam=f;return true;}
boolean in_fight=false;
int sim_current_round(){return in_fight?1:0;}
int sim_item_amount(item it){
 // decree: the hot Proclamation is owned. find: the first dig turns it up.
 if(to_int(it)==12514)return get_property("simDecree")=="true" || (get_property("simFind")=="true" && shards>0)?1:0;
 if(to_int(it)>=12501 && to_int(it)<=12506)return get_property("simUsed")=="true"?1:0;
 if(it==to_item(12416))return diamonds;
 if(it==to_item("7-Foot Dwarven mattock"))return get_property("simTool")=="true"?1:0;
 if(it==to_item(12419))return emeralds;
 if(it==to_item(12488))return oil;
 if(it==to_item(12417))return rubies;
 if(it==to_item(12418))return gems;
 if(it==to_item(12480))return used;
 if(it==to_item(12415))return picks+(get_property("simHoard")=="true"?12:0);
 if(it==to_item(12463))return shards;
 if(it==$item[designer sweatpants])return 1;
 if(it==to_item(10893))return get_property("simLocket")=="true" ? 1 : 0;
 if(it==$item[post-holiday sale coupon])return tickets;
 return 0;
}
// stored: gems left in Hagnk's and the closet by an ascension.
int sim_storage_amount(item it){return get_property("simStored")=="true" && it==to_item(12416) ? 7 : 0;}
int sim_closet_amount(item it){return get_property("simStored")=="true" && it==to_item(12416) ? 3 : 0;}
int sim_my_meat(){return cash;}
// Grimoire skills 256-261 are unknown unless the books: flag is set.
boolean sim_have_skill(skill sk){int n=to_int(sk);return n<256 || n>261 || get_property("simBooks")=="true";}
int sim_have_effect(effect ef){if(ef==$effect[A Date With Tomorrow])return get_property("simDate")=="true" && used==0?1:0;return ef==$effect[Black Day] && black ? 1:0;}
boolean sim_can_interact(){return true;}
// Coupon trouble. soldout: the 100 Meat shop runs dry, 28,500 is next. nocoupon: no
// purchase ever works. dear: the next price is above the saving. late: KoLmafia
// misses a purchase that worked. lost: Meat leaves and no coupon arrives.
int buys=0;
int sim_mall_price(item it){
 string shop=get_property("simShop");
 if(buys==0 || shop=="" || shop=="late")return 100;
 return shop=="dear"?150000:28500;
}
int sim_buy(int n,item it,int cap){
 string shop=get_property("simShop");
 int cost=sim_mall_price(it);
 buys+=1;
 print("COUPON BUY up to "+cap);
 if(shop=="nocoupon" || (buys==1 && (shop=="soldout" || shop=="dear")))return 0;
 if(cost>cap)abort("Unexpected coupon price");
 cash-=cost;
 if(shop=="lost")return 0;
 tickets+=1;
 return shop=="late"?0:1;
}
boolean sim_use(int n,item it){
 if(it==to_item(12488)){oil-=1;oil_bonus=9;return true;}
 tickets-=1;black=true;return true;
}
boolean sim_can_equip(item it){return true;}
boolean sim_equip(slot sl,item it){worn=it;return true;}
item sim_equipped_item(slot sl){return worn;}
string wall;
string last_adv="";
// 7,8 is the only fixture room with q (Quisling Souls); every other burn fights f (Fleshpile).
monster sim_last_monster(){return contains_text(last_adv,"pos=7,8") ? to_monster(2570) : to_monster(2559);}
// Mafia's in-memory list: everything except F (Fleshpile) and Q (Quisling Souls).
string sim_run_combat(string macro){
 in_fight=false;
 if(contains_text(macro,"skill 7494")){
   held_eggs(1,0,to_int(sim_last_monster()));
   set_property("_mimicEggsObtained",to_int(get_property("_mimicEggsObtained"))+1);
   set_property("simMimicExp",to_int(get_property("simMimicExp"))-50);
 }
 return worn==to_item(10893) ? "a photo of your foe appears inside it" : "You win the fight.";
}
boolean [monster] sim_get_locket_monsters(){
 boolean [monster] m;
 for i from 0 to 25 if(i!=5 && i!=16) m[to_monster(2554+i)]=true;
 return m;
}
string [int] sim_session_logs(int days){
 string [int] log;
 log[0]="crimbo26.php?action=digchoice&pos=227,-40\nEncounter: Road Closed\nTook choice 1650/1: Dig through the crystal\n"+
    "crimbo26.php?action=digchoice&pos=339,-641&page=1\nPreference lastEncounter changed\nEncounter: Road Closed\nTook choice 1650/1: Dig through the crystal\n"+
    "crimbo26.php?action=poi&pos=573,538&page=1\nEncounter: A Pile of Cold Gems\nTook choice 1652/1: Pick them Up (1)\nchoice.php?pwd&whichchoice=1652&option=1\nYou acquire Hell sapphire (102)\n";
 // morning: first login of the day with the date still active. restart: a later login,
 // without daily resets. ate: dates eaten today. nolog: no log for today.
 string login=get_property("simLogin");
 if(login=="")return log;
 if(login=="nolog"){log[0]="";return log;}
 string head="Initializing session for freedumb...\n";
 if(login!="restart")for i from 1 to 25 head+="Preference _daily"+i+" changed from 1 to 0\n";
 head+="=-=-=\n   Player Snapshot\n=-=-=\n > effects\n\n"+(login=="new"?"":"A Date With Tomorrow\n")+"Disco Leer\n\n > modifiers\n=-=-=\n";
 log[0]=head+log[0]+(login=="ate" || login=="new"?"\neat 1 pile of wet dates\nYou acquire an effect: A Date With Tomorrow (1)\n":"");
 // Yesterday's log always shows dates, which alone must not count as proof.
 if(days>1)log[1]="eat 1 pile of wet dates\n";
 return log;
}
// A small feed: A joins B (east) and C (north, the row below). B and C each have
// one unopened wall. One vein is used, one room sits behind a closed tower.
string map_page(){
 string words="";
 foreach key in $strings[all_3,physical_1,physical_2,hot_1,hot_2,cold_1,cold_2,stench_1,stench_2,spooky_1,spooky_2,sleaze_1,sleaze_2]{
   string list="";
   for i from 0 to 25 list+=(i==0?"":",")+'"'+char_at("abcdefghijklmnopqrstuvwxyz",i)+(i==9?"\\u00f6k":"ord's")+'"';
   words+=(words==""?"":",")+'"'+key+'":['+list+']';
 }
 return "<script>\nvar WORDS = {"+words+"};\nvar LIVE = {\"since\":600};\n</script>";
}
string map_feed(int since){
 string lists='"towers":{"1022000":[0,0]},"spent":[1021000],"acchidden":[]}';
 if(since==0)return '{"seq":500,"rooms":[[1021844,25,3826,0,"",0,""],[1021845,83,3826,7,"Pile of Cold Gems",0,"x.gif"],[1023177,41,3826,13,"",0,""]],"more":true}';
 if(since==500)return '{"seq":600,"rooms":[[1021000,2,0,3,"",0,""],[1022000,1,1,10,"",0,""],[1022001,17,2,3,"",1022000,""],[1021100,6,9,15,"",0,""]],"more":false,'+lists;
 if(since==550)return '{"seq":610,"rooms":[[1021846,81,3826,13,"a]]b",0,""]],"more":false,'+lists;
 if(since==560)return '{"seq":620,"rooms":[[1023177,33,3826,13,"",0,""]],'+substring(lists,0,length(lists)-1)+',"more":false,"protos":{"8":{"n":"A Whiteboard"}}}';
 abort("Unexpected map page "+since);
 return "";
}
// The public pile list: four collectable piles, one whose prompt never verifies,
// one out of reach, one already collected, one off the map and two bad rows.
string sim_pile_list(){
 print("PILE LIST DOWNLOAD");
 if(get_property("simList")=="bad")return "<html>Busy</html>";
 if(get_property("simList")!="true")return "";
 return '{"piles":[{"x":100,"y":0,"element":"cold","resist":51},'+(get_property("simPart")=="true"?'':'{"x":200,"y":0,"element":"hot","resist":45},')+'{"x":300,"y":0,"element":"cold","resist":30},'+
   '{"x":400,"y":0,"element":"spooky","resist":20},{"x":500,"y":0,"element":"stench","resist":51},{"x":573,"y":541,"element":"cold","resist":52},'+
   '{"x":150,"y":0,"element":"cold","resist":8},{"x":600,"y":600,"element":"hot","resist":40},'+
   '{"x":9999,"y":0,"element":"hot","resist":5},{"x":5,"y":0,"element":"lava","resist":5}]}';
}
string sim_visit_url(string url,boolean post){
 if(url=="https://crimbo26.lib.co.nz/piles.json" && !post)return sim_pile_list();
 if(url=="crimbo26.php" && !post)return map_page();
 matcher feed_page=create_matcher("^crimbo26[.]php[?]action=updates&since=(0|5[0-9]{2})&mine=1$",url);
 if(find(feed_page) && !post){
   if(get_property("simMap")=="true")return map_feed(to_int(group(feed_page,1)));
   if(group(feed_page,1)=="0")return "";
 }
 if(url=="crimbo26.php?action=leave"){pending_el=0;return "";}
 if(post && url=="choice.php?pwd&whichchoice=1652&option=1"){
    if(pending_el==0 || pending_el!=wearing)abort("Unexpected pile request");
    if(pending_el==4)emeralds+=reward; else if(pending_el==3)gems+=reward; else rubies+=reward;
    pending_el=0;used+=1;return "ok";
 }
 if(contains_text(url,"339,-641"))abort("Unexpected repeat wall");
 if(contains_text(url,"pos=150,0"))abort("Unexpected collected pile");
 if(contains_text(url,"action=poi&pos=151,0"))abort("Unexpected used vein");
 if(contains_text(url,"340,-641"))abort("Unexpected opened wall");
 if((url=="crimbo26.php?action=updates&since=50&mine=1" || url=="crimbo26.php?action=updates&since=51&mine=1") && !post)
   return '{"seq":101,"rooms":[[34331,0,1,0,0],[888456,1,0,13,1],[888455,1,0,13,1]],"spent":[],"protos":{"13":{"n":"Vein [x]","k":"vein"}}}';
 if(contains_text(url,"action=adventure")&&!post){used+=1;gems+=2;last_adv=url;in_fight=get_property("simMimic")=="true";return worn==to_item(10893) ? (contains_text(url,"pos=7,8") ? "Your lover's locket emits a brief pulse of warm light as a photo of your foes appears inside it." : "Your lover's locket emits a brief pulse of warm light as a photo of your foe appears inside it.") : "";}
 if(contains_text(url,"action=poi")&&!post){
   last_poi=url;
   // Default veins: 70,0 always pays. 71-84,0 pay only with the steady: flag.
   if(contains_text(url,"pos=70,0") || (get_property("simSteady")=="true" && find(create_matcher("pos=(?:7[1-9]|8[0-4]),0",url))))
     return '<form><input name=whichchoice value=1647><input name=option value=1><input value="Mine the Vein (1 Adventure)"></form>';
   boolean offer=get_property("simOffer")=="true";
   if((contains_text(url,"pos=11,0") || contains_text(url,"pos=60,0")) && my_ascensions()>801 && !offer)return "You already experienced a bonanza today.";
   if(contains_text(url,"pos=12,0") || (offer && (contains_text(url,"pos=11,0") || contains_text(url,"pos=60,0")))){
     if(my_ascensions()>801 && !offer)return "You already experienced a bonanza today.";
     return "You found a huge vein of gems! It's a real bonanza! Adventure Again: <input name=whichchoice value=1658><input name=option value=1>Take a Bunch (1 Adventure)";
   }
   // deep: the real requirement is higher than the list says.
   if(contains_text(url,"pos=100,0") && get_property("simDeep")=="true")return "A Pile of Cold Gems (requires 60 cold resistance)";
   if(contains_text(url,"573,541"))return "A Pile of Cold Gems (requires 52 cold resistance)";
   if(contains_text(url,"pos=500,0")){
     if(pile_res(4)<51)return "A Pile of Stench Gems (requires 51 stench resistance)";
     pending_el=4;reward=102;
     return 'A Pile of Stench Gems Hell emeralds<form><input name=whichchoice value=1652><input name=option value=1><input type=submit value="Pick them Up (1)"></form>';
   }
   if(contains_text(url,"pos=400,0"))return "A Pile of Spooky Gems <form><input name=whichchoice value=1653><input name=option value=1>Pick them Up (1)</form>";
   if(find(create_matcher("pos=[123]00,0",url))){
     int el=contains_text(url,"200,0")?2:3;
     reward=el==2?90:(contains_text(url,"100,0")?102:60);
     string label=el==2?"Hot":"Cold";
     if(wearing!=el)return "A Pile of "+label+" Gems (requires "+(reward/2)+" "+label+" resistance)";
     pending_el=el;
     return "A Pile of "+label+" Gems "+(el==2?"Hell rubies":"Hell sapphires")+'<form><input name=whichchoice value=1652><input name=option value=1><input type=submit value="Pick them Up (1)"></form>';
   }
   if(contains_text(url,"pos=1,0"))return '<form><input name=whichchoice value=1647><input name=option value=1><input value="Mine the Vein (1 Adventure)"></form>';
   if(contains_text(url,"pos=2,0"))return '<form><input name=whichchoice value=1646><input name=option value=1><input value="Carve Some Out (1 Adventure)"></form>';
   return '<form><input name=whichchoice value=1649><input name=option value=1><input value="Hand it Over (1)"></form>';
 }
 if(post && url=="choice.php?whichchoice=1658&option=1&pwd"){
   if(my_ascensions()!=801 && get_property("simOffer")!="true")abort("Unexpected second bonanza");
   used+=1;
   // lastgems: the vein's final 100, worded differently. nogems: nothing arrives.
   if(get_property("simTake")=="nogems")return "Something else happened";
   if(get_property("simTake")=="lastgems"){emeralds+=100;return "You scoop up what is left. You acquire Hell emerald (100)";}
   emeralds+=1000;
   return "You take 1,000 gems. You acquire 1,000 Hell emeralds";
 }
 if(post && url=="choice.php?pwd&whichchoice=1647&option=1"){used+=1;if(find(create_matcher("pos=[78][0-9],0",last_poi)))diamonds+=5;else gems+=5;return "ok";}
 if(post && url=="choice.php?pwd&whichchoice=1646&option=1"){used+=1;cash+=1000;return "ok";}
 int price=(10000+1000*(bought+to_int(get_property("simBought"))))*(95-(worn==$item[designer sweatpants]?5:0)-(black?10:0));
 if (contains_text(url,"action=digchoice")) wall=url;
 if (starts_with(url,"crimbo26.php?action=digchoice")) return picks==0?"Road Closed You have no Crimbonium pickaxes":'Road Closed <form><input name=whichchoice value=1650><input name=option value=1><input value="Dig through the crystal"></form>';
 if (url=="shop.php?whichshop=unclep" && get_property("simShut")=="true")return "closed";
 if (url=="shop.php?whichshop=unclep")return '<tr rel="1761"><td>Crimbonium pickaxe</td><td>'+price+' Meat</td></tr>';
 if (post && contains_text(url,"whichrow=1761")){cash-=price;bought+=1;picks+=1;black=false;return "bought";}
 if (post && url=="choice.php?pwd&whichchoice=1650&option=1"){
   if(get_property("simStuck")=="true" || contains_text(wall,"pos=6,0"))return "Unknown result pwd=neverprintthis";
   if(contains_text(wall,"pos=7,0"))return "That wall is already open.";
   // Live wording, 2026-12-17: another player opened the wall after the map import.
   if(contains_text(wall,"pos=9,0"))return "Results: Somebody already broke through there. Adventure Again: Back to the Endless Hell Labyrinth";
   if(contains_text(wall,"pos=20,5")){shards+=1;picks+=10;return "dug. You find a stash of Crimbonium pickaxes!";}
   shards+=1;picks-=1;return "dug";
 }
 abort("Unexpected request "+url);
 return "";
}
// The mall store and pick listings for flip. nomall: nobody sells picks. lowmall: they
// sell for 850,000. falling: they drop to 850,000 after the first search. display: one
// pick is in the display case. noshop: no store.
int shopq=0;
int shopp=0;
int searches=0;
string sim_cli_execute_output(string cmd){
 if(cmd!="searchmall Crimbonium pickaxe")abort("Unexpected command "+cmd);
 searches+=1;
 string m=get_property("simMall");
 if(m=="none")return "No results found.";
 int low=m=="low" || (m=="falling" && searches>1) ? 850000 : 1875000;
 // KoLmafia's format: one line per price, all stores at that price added together.
 string out=shopq>0 ? "  "+to_string(shopq,"%,d")+" @ "+to_string(shopp,"%,d")+" meat\n" : "";
 return "Searching for \"Crimbonium pickaxe\"...\nSearch complete.\n16,777,215 @ 950,000 meat\n  1 @ "+to_string(low,"%,d")+" meat\n"+out+"  4 @ "+to_string(low+25000,"%,d")+" meat\n";
}
boolean sim_have_shop(){return get_property("simNoShop")!="true";}
boolean sim_put_shop(int price,int limit,int qty,item it){
 if(it!=to_item(12415) || qty>picks)abort("Unexpected listing of "+qty+" "+it);
 picks-=qty;shopq+=qty;shopp=price;
 return true;
}
int sim_shop_amount(item it){return it==to_item(12415)?shopq:0;}
int sim_shop_price(item it){return it==to_item(12415)?shopp:0;}
int sim_display_amount(item it){return it==to_item(12415) && get_property("simDisplay")=="true" ? 1 : display_amount(it);}
