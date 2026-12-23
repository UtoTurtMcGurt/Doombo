import java.io.File;
import java.util.HashMap;
import net.sourceforge.kolmafia.*;
import net.sourceforge.kolmafia.textui.*;
import net.sourceforge.kolmafia.preferences.Preferences;

class Offline {
    static final String[] SOULS = {"Flame-Broiled", "Flash-Frozen", "Bile-Drowned", "Oblivion-Haunted", "Lard-Bound"};
    static final String[][] RESISTS = {{"Cold", "Spooky"}, {"Sleaze", "Stench"}, {"Hot", "Spooky"}, {"Sleaze", "Cold"}, {"Stench", "Hot"}};

    // Runs the script's own familiar code against KoLmafia's real maximizer.
    static void familiars(String owned) {
        var set = java.util.Arrays.asList(owned.split(" "));
        var terrarium = new java.util.ArrayList<FamiliarData>();
        if (set.contains("parrot")) terrarium.add(FamiliarData.registerFamiliar(72, 400));
        if (set.contains("prophet")) terrarium.add(FamiliarData.registerFamiliar(331, 400));
        for (int i = 0; i < 5; i++) if (set.contains("souls") || set.contains("newsouls")) {
            // KoLmafia learns the name from the terrarium before it has the modifiers.
            String name = SOULS[i] + " Soul";
            if (net.sourceforge.kolmafia.persistence.FamiliarDatabase.getFamiliarName(9001 + i) == null)
                net.sourceforge.kolmafia.persistence.FamiliarDatabase.registerFamiliar(9001 + i, name, "x.gif");
            terrarium.add(FamiliarData.registerFamiliar(9001 + i, 400));
            if (set.contains("souls"))
                net.sourceforge.kolmafia.persistence.ModifierDatabase.overrideModifier(ModifierType.FAMILIAR, name,
                    RESISTS[i][0] + " Resistance: [floor(W/10)+1], " + RESISTS[i][1] + " Resistance: [floor(W/10)+1]");
        }
        for (var familiar : terrarium) KoLCharacter.addFamiliar(familiar);
        var script = new AshRuntime();
        if (!script.validate(new File("scripts/familiars.ash"), null)) throw new Error("Invalid familiar test");
        script.execute("main", new Object[]{"specs"});
        for (var familiar : terrarium) {
            KoLCharacter.setFamiliar(familiar);
            script.execute("main", new Object[]{"active"});
        }
        KoLCharacter.setFamiliar(FamiliarData.NO_FAMILIAR);
        script.execute("main", new Object[]{"active"});
        for (var familiar : terrarium) KoLCharacter.removeFamiliar(familiar);
    }

    public static void main(String[] commands) throws Exception {
        try {
            RequestLogger.openCustom(System.out);
            KoLCharacter.reset("freedumb");
            KoLCharacter.setAscensions(801);
            // KoLmafia learns the used Grimoires only when the player gets one.
            for (int i = 1; i <= 6; i++)
                net.sourceforge.kolmafia.persistence.ItemDatabase.registerItem(12500 + i, "used book " + i, "9990" + i);
            for (int i = 12514; i <= 12518; i++)
                if (net.sourceforge.kolmafia.persistence.ItemDatabase.getItemName(i) == null)
                    net.sourceforge.kolmafia.persistence.ItemDatabase.registerItem(i, "test proclamation " + i, "9980" + i);
            var parser = new Parser(new File("scripts/doombo.ash"), new HashMap<>());
            parser.parse();
            if (!parser.getDiagnostics().isEmpty()) throw new Error(parser.getDiagnostics().toString());
            // Mimic state at the start: one unholy diver egg and four 1-Horned Demon eggs, 4/11 made.
            Preferences.setString("mimicEggMonsters", "745:1,2580:4");
            Preferences.setString("_mimicEggsObtained", "4");
            Preferences.setString("_mimicEggsDonated", "0");
            Preferences.setString("simMimicExp", "200");
            for (String command : commands) {
                if (command.equals("check")) KoLCharacter.setAscensions(802);
                // Optional "flag+flag:" prefix sets mock state for this command only.
                String flags = command.matches("^[a-z+]+:.*") ? command.substring(0, command.indexOf(':')) : "";
                String run = flags.isEmpty() ? command : command.substring(flags.length() + 1);
                var set = java.util.Arrays.asList(flags.split("\\+"));
                Preferences.setBoolean("simOverdrunk", set.contains("drunk"));
                Preferences.setBoolean("simLocket", set.contains("locket"));
                Preferences.setBoolean("simMimic", set.contains("mimic"));
                // Leave one donation open: r29532 also donates the 1-Horned Demon.
                if (Preferences.getInteger("_mimicEggsDonated") > 2) Preferences.setString("_mimicEggsDonated", "2");
                Preferences.setBoolean("simNoop", set.contains("noop"));
                Preferences.setBoolean("simMap", set.contains("feed") || set.contains("nomap"));
                Preferences.setBoolean("simTool", set.contains("tool"));
                // fresh: a new leg for pickaxes. one, two: picks already bought by hand.
                if (set.contains("fresh")) {
                    for (String name : new String[]{"purchases", "legpicks", "walls", "clusters"})
                        java.nio.file.Files.deleteIfExists(java.nio.file.Path.of("data/doombo26_freedumb_" + name + ".txt"));
                    Preferences.setString("doomboDailyPickCap", "");
                }
                Preferences.setString("simBought", set.contains("two") ? "2" : set.contains("one") ? "1" : "0");
                Preferences.setBoolean("simDecree", set.contains("decree"));
                Preferences.setBoolean("simFind", set.contains("find"));
                String shop = "";
                for (String name : new String[]{"soldout", "nocoupon", "dear", "late", "lost"}) if (set.contains(name)) shop = name;
                Preferences.setString("simShop", shop);
                Preferences.setString("simTake", set.contains("lastgems") ? "lastgems" : set.contains("nogems") ? "nogems" : "");
                Preferences.setBoolean("simShut", set.contains("shut"));
                Preferences.setString("simMall", set.contains("nomall") ? "none" : set.contains("lowmall") ? "low" : set.contains("falling") ? "falling" : "");
                Preferences.setBoolean("simDisplay", set.contains("display"));
                Preferences.setBoolean("simNoShop", set.contains("noshop"));
                Preferences.setBoolean("simPoor", set.contains("poor"));
                Preferences.setBoolean("simHoard", set.contains("hoard"));
                Preferences.setBoolean("simStuck", set.contains("stuck"));
                // list, badlist: the public pile list loads, or returns junk. forget: no measured piles.
                Preferences.setString("simList", set.contains("badlist") ? "bad" : set.contains("list") ? "true" : "");
                // part: the list is missing the pile at 200,0.
                Preferences.setBoolean("simPart", set.contains("part"));
                Preferences.setBoolean("simDeep", set.contains("deep"));
                if (set.contains("forget"))
                    for (String name : new String[]{"requirements", "pile_bounds"})
                        java.nio.file.Files.deleteIfExists(java.nio.file.Path.of("data/doombo26_freedumb_" + name + ".txt"));
                Preferences.setBoolean("simUsed", set.contains("used"));
                Preferences.setBoolean("simBooks", set.contains("books"));
                Preferences.setBoolean("simSteady", set.contains("steady"));
                Preferences.setBoolean("simRich", set.contains("rich"));
                // reset: forget pickups, harvests and bonanzas made by earlier tests.
                if (set.contains("reset")) {
                    for (String name : new String[]{"piles", "harvest", "claims", "eligibility"})
                        java.nio.file.Files.deleteIfExists(java.nio.file.Path.of("data/doombo26_freedumb_" + name + ".txt"));
                    java.nio.file.Files.writeString(java.nio.file.Path.of("data/doombo26_freedumb_piles.txt"), "888594\t20261201 3 8 16\n");
                    java.nio.file.Files.writeString(java.nio.file.Path.of("data/doombo26_freedumb_harvest.txt"), "888595\t20261201/800\n");
                    java.nio.file.Files.writeString(java.nio.file.Path.of("data/doombo26_freedumb_veins.txt"), "-1\t100\n888504\t99\n");
                }
                if (set.contains("nomap")) java.nio.file.Files.deleteIfExists(java.nio.file.Path.of("data/doombo26_freedumb_current.txt"));
                Preferences.setBoolean("simStored", set.contains("stored"));
                String login = "";
                for (String name : new String[]{"morning", "restart", "ate", "new", "nolog"}) if (set.contains(name)) login = name;
                Preferences.setString("simLogin", login);
                Preferences.setBoolean("simDate", set.contains("date"));
                Preferences.setBoolean("simOffer", set.contains("offer") || set.contains("later") || set.contains("last"));
                // offer, later: third and fourth ascensions today whose bonanza is still open.
                if (set.contains("last")) KoLCharacter.setAscensions(805);
                else if (set.contains("later")) KoLCharacter.setAscensions(804);
                else if (set.contains("offer")) KoLCharacter.setAscensions(803);
                else if (KoLCharacter.getAscensions() >= 803) KoLCharacter.setAscensions(802);
                Preferences.setString("simHp", set.contains("lowhp") ? "1000" : "");
                KoLmafia.forceContinue();
                if (command.startsWith("familiars ")) {
                    System.out.println("TEST " + command);
                    familiars(command.substring(10));
                    continue;
                }
                var script = new AshRuntime();
                if (!script.validate(new File("scripts/test.ash"), null)) throw new Error("Invalid test script");
                System.out.println("TEST " + command);
                script.execute("main", new Object[]{run});
            }
        } catch (Throwable error) {
            error.printStackTrace();
            System.exit(1);
        }
        System.exit(0);
    }
}
