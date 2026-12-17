// Read the game's in-memory Accessible Mode lists, including collapsed groups.
function doomboSnapshot(w) {
  const acc = w.c26acc();
  const rooms = new Map();
  function add(id, state, name) {
    if (!Number.isInteger(id) || id < 0 || id >= 1333 ** 2) throw Error("Unexpected room ID");
    const x = id % 1333 - 666, y = Math.floor(id / 1333) - 666;
    const dig = state === "dig";
    rooms.set(id, [id, state, dig ? "-" : w.c26roomcode(x,y) || "-",
      dig ? 0 : w.c26elat(x,y), name || "-", "-"]);
  }
  for (const group of Object.values(acc.fight))
    for (const e of group) add(e.i, "fight", e.n);
  const fights = rooms.size;
  if (!fights) throw Error("No accessible rooms loaded");
  let pois = 0;
  for (const [label, group] of Object.entries(acc.poi)) {
    for (const e of group) {
      const row = rooms.get(e.i);
      if (!row) throw Error("POI missing its fight room");
      row[5] = label;
      pois++;
    }
  }
  for (const id of w.c26locked().locked)
    if (!rooms.has(id)) add(id, "locked", w.c26title(id));
  for (const group of Object.values(acc.dig))
    for (const e of group) if (!rooms.has(e.i)) add(e.i, "dig", "Next to " + e.n);
  const rows = Array.from(rooms.values(), row =>
    row.map(v => String(v).replace(/[\t\r\n]/g, " ")).join("\t"));
  return {rows, fights, pois};
}

async function doomboMap(log) {
  const frame = document.createElement("iframe");
  frame.style.cssText = "position:absolute;left:-3000px;width:900px;height:600px";
  frame.src = "/crimbo26.php";
  document.body.append(frame);
  let w, prior;
  try {
    for (let i = 0; i < 240; i++) {
      await new Promise(resolve => setTimeout(resolve, 500));
      w = frame.contentWindow;
      if (!w.c26acc || w.c26mode()[0] !== "live") continue;
      if (prior === undefined) {
        prior = w.localStorage.getItem("c26acc");
        w.c26setacc(true);
      }
      if (w.c26acc()?.on) {
        log("Reading Accessible Mode...");
        return doomboSnapshot(w);
      }
    }
    throw Error("Map timed out. Check that the Labyrinth opens in this relay browser.");
  } finally {
    if (prior === null) w.localStorage.removeItem("c26acc");
    else if (prior !== undefined) w.localStorage.setItem("c26acc", prior);
    frame.remove();
  }
}

async function doomboPost(op, previous = "", part = 0, rows = "") {
  const response = await fetch(location.pathname, {
    method: "POST", body: new URLSearchParams({op, previous, part, rows})
  });
  const result = (await response.text()).trim();
  if (!response.ok || !result.startsWith("OK:")) throw Error("Relay failed during " + op + " (part " + part + ")");
  return result.slice(3);
}

if (typeof document !== "undefined") {
  const button = document.getElementById("full");
  const log = msg => document.getElementById("log").textContent = msg;
  button.onclick = async () => {
    button.disabled = true;
    try {
      log("Loading the Labyrinth...");
      const previous = await doomboPost("index");
      const {rows, fights, pois} = await doomboMap(log);
      const stamp = new Date().toISOString().slice(0,19);
      for (let i = 0; i < rows.length; i += 5000) {
        log("Saving " + i + " of " + rows.length);
        await doomboPost("save", previous, i/5000, rows.slice(i,i+5000).join("\n") + "\n");
      }
      await doomboPost("commit", previous, 0, [Date.now(),rows.length,stamp].join(","));
      log("Saved " + fights + " fight rooms, " + pois + " visible POIs, " + rows.length + " total entries including locked rooms and dig sites. Run doombo scan.");
    } catch (e) { log(e.message); }
    finally { button.disabled = false; }
  };
}
