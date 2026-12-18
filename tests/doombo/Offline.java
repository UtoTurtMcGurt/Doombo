import java.io.File;
import java.util.HashMap;
import net.sourceforge.kolmafia.*;
import net.sourceforge.kolmafia.textui.*;
import net.sourceforge.kolmafia.preferences.Preferences;

class Offline {
    public static void main(String[] commands) throws Exception {
        try {
            RequestLogger.openCustom(System.out);
            KoLCharacter.reset("freedumb");
            KoLCharacter.setAscensions(801);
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
                Preferences.setBoolean("simNoop", set.contains("noop"));
                Preferences.setBoolean("simMap", set.contains("feed") || set.contains("nomap"));
                if (set.contains("nomap")) java.nio.file.Files.deleteIfExists(java.nio.file.Path.of("data/doombo26_freedumb_current.txt"));
                Preferences.setBoolean("simStored", set.contains("stored"));
                Preferences.setBoolean("simDate", set.contains("date"));
                Preferences.setBoolean("simOffer", set.contains("offer") || set.contains("later"));
                // offer, later: third and fourth ascensions today whose bonanza is still open.
                if (set.contains("later")) KoLCharacter.setAscensions(804);
                else if (set.contains("offer")) KoLCharacter.setAscensions(803);
                else if (KoLCharacter.getAscensions() >= 803) KoLCharacter.setAscensions(802);
                Preferences.setString("simHp", set.contains("lowhp") ? "1000" : "");
                KoLmafia.forceContinue();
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
