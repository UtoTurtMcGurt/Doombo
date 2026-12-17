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
            for (String command : commands) {
                if (command.equals("check")) KoLCharacter.setAscensions(802);
                boolean drunk = command.startsWith("drunk:");
                boolean locket = command.startsWith("locket:");
                Preferences.setBoolean("simOverdrunk", drunk);
                Preferences.setBoolean("simLocket", locket);
                String run = command.replaceFirst("^(drunk|locket):", "");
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
