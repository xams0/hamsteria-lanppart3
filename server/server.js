// Serveur de course Hamsteria (Speedrun Timer).
//  - Port joueurs (TCP, JSON ligne par ligne) : les mods des joueurs s'y connectent.
//  - Page admin (HTTP) : lancer le départ, suivre le classement en direct.
//
// Usage : node server.js [--port 24680] [--admin-port 8080] [--admin-host 127.0.0.1] [--admin-key secret]
// Par défaut la page admin n'est accessible que depuis ce PC (127.0.0.1).

"use strict";
const net = require("net");
const http = require("http");
const fs = require("fs");
const path = require("path");
const os = require("os");

// ------------------------------------------------------------------ Options

function arg(name, fallback) {
	const i = process.argv.indexOf("--" + name);
	return i > 0 && i + 1 < process.argv.length ? process.argv[i + 1] : fallback;
}
const GAME_PORT = Number(arg("port", 24680));
const ADMIN_PORT = Number(arg("admin-port", 8080));
const ADMIN_HOST = arg("admin-host", "127.0.0.1");
const ADMIN_KEY = arg("admin-key", "");
const COUNTDOWN_MS = 5000;
// Délai avant le "5" pour que l'ordre de départ arrive chez tout le monde.
const START_MARGIN_MS = 1500;
const RESULTS_FILE = path.join(__dirname, "results.json");

// Ordre officiel du parcours (celui du menu « Checkpoints » du jeu, relevé dans la démo).
// Sert à signaler un CP franchi avant un autre, et à disqualifier un joueur arrivé sans avoir
// franchi tous les CP (il a forcément glitché).
const COURSE = [
	["RollUp", "Roll Up"], ["FirstJump", "First Jump"], ["FlatRails", "Flat Rails"], ["RollingLog", "Rolling Log"],
	["Gnomes", "Gnomes"], ["BigFan", "Big Fan"], ["SpiralRails", "Spiral Rails"], ["HalfPipeTop", "Half Pipe Top"],
	["GlassTubes", "Glass Tubes"], ["HalfPipeBottom", "Half Pipe Bottom"], ["AntiGrav", "Anti Gravity"],
	["FirstLauncher", "Launcher #1"], ["WoodJumps", "Wood Jumps"], ["Swings", "Swings"], ["TripleRollUp", "Triple Roll Up"],
	["SecondLauncher", "Launcher #2"], ["WallRide", "Wall Ride"], ["SeeSaws", "See Saws"], ["OneFlipper", "Single Flipper"],
	["SpinningCups", "Spinning Cups"], ["Lollipops", "Lollipops"], ["TripleFlipper", "Triple Flipper"],
	["SpeedTunnel", "Speed Tunnel"], ["PretzelRails", "Pretzel Rails"], ["SpiralRideInside", "Spiral Ride Inside"],
	["WallRideJumps", "Wall Ride Jumps"], ["SpiralRideOnTop", "Spiral Ride On Top"], ["EndingFlipper", "Ending YEET"],
].map(([id, label], i) => ({ id: id + "Checkpoint", label, idx: i + 1 }));
const COURSE_BY_ID = new Map(COURSE.map((c) => [c.id, c]));
const cpRef = (c) => ({ idx: c.idx, label: c.label });

const now = () => Number(process.hrtime.bigint() / 1000n) / 1000; // ms, monotone

// ------------------------------------------------------------------ État

// Temps de course : elapsed = now - startAt une fois les joueurs libérés (releaseAt).
// Une pause fige le temps (frozenElapsed) ; à la reprise, startAt est décalé pour exclure la pause.
const race = {
	id: 1,
	phase: "lobby", // lobby | running | paused | finished
	startAt: 0,
	releaseAt: 0, // instant où les hamsters sont libérés (départ ou reprise)
	frozenElapsed: -1, // temps figé en pause / à la fin
	endReason: "", // "time" (temps écoulé) | "stop" (STOP admin) | "all_finished" (tous arrivés)
	durationMs: 45 * 60 * 1000,
	autoEnd: true, // terminer la course quand tous les joueurs connectés sont arrivés
};

function raceElapsed(t = now()) {
	if (race.phase === "lobby") return 0;
	if (race.phase === "paused" || race.phase === "finished") return race.frozenElapsed;
	return t < race.releaseAt ? race.releaseAt - race.startAt : t - race.startAt;
}

/** @type {Map<string, any>} id joueur -> joueur */
const players = new Map();

function newResults(player) {
	player.splits = []; // { cp, n, ms, idx, label } — idx = rang dans l'ordre officiel (0 si inconnu)
	player.finishMs = -1;
	player.dsq = false; // arrivé sans avoir franchi tous les CP
	player.missing = []; // CP manquants à l'arrivée
	player.orderIssues = []; // historique : CP franchi alors que des CP précédents manquaient
	player.raced = false; // a pris le départ de la course en cours
	player.status = player.connected ? "menu" : "offline";
}

function furthestCheckpoint(player) {
	let furthest = null;
	for (const s of player.splits) {
		const c = COURSE_BY_ID.get(s.cp);
		if (c && (!furthest || c.idx > furthest.idx)) furthest = c;
	}
	return furthest;
}

// CP pas encore franchis alors qu'un CP plus loin dans le parcours l'est (ex. CP 2 pris avant le CP 1).
// Revalider ces CP plus tard est accepté : ils disparaissent alors de la liste.
function skippedCheckpoints(player) {
	const furthest = furthestCheckpoint(player);
	if (!furthest) return [];
	const passed = new Set(player.splits.map((s) => s.cp));
	return COURSE.filter((c) => c.idx < furthest.idx && !passed.has(c.id));
}

function missingCheckpoints(player) {
	const passed = new Set(player.splits.map((s) => s.cp));
	return COURSE.filter((c) => !passed.has(c.id));
}

function orderMessage(player) {
	const furthest = furthestCheckpoint(player);
	return { t: "order", race: race.id, skipped: skippedCheckpoints(player).map(cpRef), furthest: furthest ? cpRef(furthest) : null };
}

function verdictMessage(player) {
	return { t: "verdict", race: race.id, dsq: player.dsq, missing: player.missing.map(cpRef) };
}

// Statut affiché : une arrivée est définitive (même de retour au menu), et peut être une disqualification.
function finishedStatus(player) {
	return player.dsq ? "dsq" : "finished";
}

function raceStateMessage() {
	return {
		t: "state",
		race: race.id,
		phase: race.phase,
		start_at: race.startAt,
		release_at: race.releaseAt,
		frozen_elapsed: race.frozenElapsed,
		stopped: race.endReason === "stop",
		end_reason: race.endReason,
		duration_ms: race.durationMs,
	};
}

// Fin de course commune (temps écoulé, STOP, tous arrivés) : temps figés + sauvegarde.
function endRace(reason) {
	race.frozenElapsed = reason === "time" ? race.durationMs : raceElapsed();
	race.endReason = reason;
	race.phase = "finished";
	const labels = { time: "Temps écoulé !", stop: "STOP : course arrêtée", all_finished: "Tous les joueurs sont arrivés : fin de course" };
	log(`${labels[reason]} (${fmt(race.frozenElapsed)})`);
	broadcast(raceStateMessage());
	saveResults();
}

// Participants = joueurs qui ont pris le départ (connectés ou non : un joueur qui a planté
// bloque la fin automatique tant qu'il n'est pas arrivé ; l'admin peut toujours faire STOP).
function checkAllFinished() {
	if (!race.autoEnd || race.phase !== "running") return;
	const participants = [...players.values()].filter((p) => p.raced);
	if (participants.length && participants.every((p) => p.finishMs >= 0)) endRace("all_finished");
}

function setAutoEnd(on) {
	race.autoEnd = on;
	log(`Fin automatique quand tous sont arrivés : ${on ? "activée" : "désactivée"}`);
	checkAllFinished();
	notifyAdmins();
	return null;
}

function broadcast(msg) {
	const line = JSON.stringify(msg) + "\n";
	for (const p of players.values()) if (p.socket) p.socket.write(line);
	notifyAdmins();
}

function startRace(durationMin) {
	if (race.phase !== "lobby") return "La course n'est pas en attente (fais « Nouvelle course » d'abord).";
	race.durationMs = Math.max(0, Math.round(Number(durationMin) * 60 * 1000)) || 0;
	race.startAt = race.releaseAt = now() + START_MARGIN_MS + COUNTDOWN_MS;
	race.frozenElapsed = -1;
	race.endReason = "";
	race.phase = "running";
	log(`Départ lancé (course #${race.id}, limite ${race.durationMs ? fmt(race.durationMs) : "aucune"})`);
	broadcast(raceStateMessage());
	return null;
}

function pauseRace() {
	if (race.phase !== "running") return "La course n'est pas en cours.";
	race.frozenElapsed = raceElapsed();
	race.phase = "paused";
	log(`PAUSE à ${fmt(race.frozenElapsed)}`);
	broadcast(raceStateMessage());
	return null;
}

// Reprise avec le même compte à rebours que le départ ; le chrono repart de la valeur figée.
function resumeRace() {
	if (race.phase !== "paused") return "La course n'est pas en pause.";
	race.releaseAt = now() + START_MARGIN_MS + COUNTDOWN_MS;
	race.startAt = race.releaseAt - race.frozenElapsed;
	race.frozenElapsed = -1;
	race.phase = "running";
	log("Reprise de la course (compte à rebours)");
	broadcast(raceStateMessage());
	return null;
}

function stopRace() {
	if (race.phase !== "running" && race.phase !== "paused") return "Aucune course en cours.";
	endRace("stop");
	return null;
}

function resetRace() {
	if (race.phase === "running" || race.phase === "paused") return "Arrête d'abord la course (STOP).";
	saveResults();
	race.id += 1;
	race.phase = "lobby";
	race.startAt = race.releaseAt = 0;
	race.frozenElapsed = -1;
	race.endReason = "";
	for (const p of players.values()) newResults(p);
	// Les joueurs déconnectés disparaissent à la nouvelle course.
	for (const [id, p] of players) if (!p.connected) players.delete(id);
	log(`Nouvelle course #${race.id} : chrono remis à zéro, en attente`);
	broadcast(raceStateMessage());
	return null;
}

setInterval(() => {
	if (race.phase === "running" && race.durationMs > 0 && raceElapsed() >= race.durationMs) endRace("time");
}, 100);

// Classement : arrivés valides (par temps), puis non arrivés (par nombre de CP, puis temps au dernier CP),
// puis disqualifiés (arrivés sans tous les CP).
function ranking() {
	const group = (p) => (p.finishMs >= 0 ? (p.dsq ? 2 : 0) : 1);
	const list = [...players.values()];
	list.sort((a, b) => {
		if (group(a) !== group(b)) return group(a) - group(b);
		if (group(a) !== 1) return a.finishMs - b.finishMs;
		if (a.splits.length !== b.splits.length) return b.splits.length - a.splits.length;
		const al = a.splits.length ? a.splits[a.splits.length - 1].ms : Infinity;
		const bl = b.splits.length ? b.splits[b.splits.length - 1].ms : Infinity;
		if (al !== bl) return al - bl;
		return a.name.localeCompare(b.name);
	});
	return list.map((p) => ({
		id: p.id,
		name: p.name,
		connected: p.connected,
		status: p.connected ? p.status : "offline",
		address: p.address,
		splits: p.splits,
		finish_ms: p.finishMs,
		dsq: p.dsq,
		missing: p.missing.map(cpRef),
		skipped: skippedCheckpoints(p).map(cpRef),
		order_issues: p.orderIssues,
	}));
}

function snapshot() {
	return {
		race: race.id,
		phase: race.phase,
		start_at: race.startAt,
		release_at: race.releaseAt,
		frozen_elapsed: race.frozenElapsed,
		end_reason: race.endReason,
		auto_end: race.autoEnd,
		duration_ms: race.durationMs,
		server_now: now(),
		countdown_ms: COUNTDOWN_MS,
		course_length: COURSE.length,
		players: ranking(),
	};
}

function saveResults() {
	if (race.phase === "lobby" && ![...players.values()].some((p) => p.splits.length || p.finishMs >= 0)) return;
	let all = [];
	try { all = JSON.parse(fs.readFileSync(RESULTS_FILE, "utf8")); } catch { /* premier enregistrement */ }
	all = all.filter((r) => r.race !== race.id);
	all.push({ race: race.id, saved_at: new Date().toISOString(), duration_ms: race.durationMs, ranking: ranking() });
	fs.writeFileSync(RESULTS_FILE, JSON.stringify(all, null, 2));
}

// ------------------------------------------------------------------ Joueurs (TCP)

const gameServer = net.createServer((socket) => {
	socket.setNoDelay(true);
	socket.setEncoding("utf8");
	const address = socket.remoteAddress.replace(/^::ffff:/, "");
	let player = null;
	let buffer = "";

	const send = (msg) => socket.write(JSON.stringify(msg) + "\n");

	socket.on("data", (chunk) => {
		buffer += chunk;
		let i;
		while ((i = buffer.indexOf("\n")) >= 0) {
			const line = buffer.slice(0, i);
			buffer = buffer.slice(i + 1);
			let msg;
			try { msg = JSON.parse(line); } catch { continue; }
			handle(msg);
		}
		if (buffer.length > 65536) socket.destroy();
	});

	function handle(msg) {
		if (msg.t === "ping") {
			send({ t: "pong", c: msg.c, s: now() });
			return;
		}
		if (msg.t === "hello") {
			const id = String(msg.id || address).slice(0, 64);
			player = players.get(id);
			if (!player) {
				player = { id, connected: true };
				newResults(player);
				players.set(id, player);
			}
			if (player.socket && player.socket !== socket) player.socket.destroy();
			player.socket = socket;
			player.connected = true;
			player.address = address;
			player.name = String(msg.name || "Joueur").slice(0, 32);
			// Reconnexion en pleine course : on récupère ce que le joueur a fait hors ligne.
			if (msg.race === race.id) {
				for (const s of msg.splits || []) addSplit(s.cp, s.ms);
				if (msg.finish_ms >= 0 && player.finishMs < 0) recordFinish(Number(msg.finish_ms));
				if (player.splits.length || player.finishMs >= 0) player.raced = true;
			}
			// Admin = joueur qui joue sur le PC du serveur (même IP) : il a droit aux outils de test (F1).
			player.admin = isServerAddress(address);
			log(`${player.name} connecté (${address})${player.admin ? " [admin]" : ""}`);
			send(raceStateMessage());
			send({ t: "role", admin: player.admin });
			// Le joueur récupère ses résultats de la course en cours (ex. jeu relancé après un plantage) :
			// un joueur arrivé reste arrivé.
			if (player.splits.length || player.finishMs >= 0) {
				send({ t: "restore", race: race.id, splits: player.splits.map((s) => ({ cp: s.cp, ms: s.ms })), finish_ms: player.finishMs });
				send(orderMessage(player));
				if (player.finishMs >= 0) send(verdictMessage(player));
			}
			notifyAdmins();
			return;
		}
		if (!player || msg.race !== race.id) return;

		if (msg.t === "status") {
			// Une arrivée est définitive, même si le joueur retourne au menu.
			player.status = player.finishMs >= 0 ? finishedStatus(player) : String(msg.status);
			if (player.status === "racing") player.raced = true;
		} else if (msg.t === "split") {
			player.raced = true;
			addSplit(msg.cp, msg.ms);
			send(orderMessage(player));
		} else if (msg.t === "finish") {
			if (player.finishMs < 0) {
				player.raced = true;
				recordFinish(Number(msg.ms));
				send(verdictMessage(player));
				checkAllFinished();
			}
		}
		notifyAdmins();
	}

	function addSplit(cp, ms) {
		cp = String(cp);
		if (player.splits.some((s) => s.cp === cp)) return;
		const course = COURSE_BY_ID.get(cp);
		const furthestBefore = furthestCheckpoint(player);
		const split = { cp, n: player.splits.length + 1, ms: Number(ms), idx: course ? course.idx : 0, label: course ? course.label : cp };
		player.splits.push(split);
		// CP précédents pas encore franchis au moment de franchir celui-ci : anomalie d'ordre (gardée pour l'admin).
		const missingBefore = course ? COURSE.filter((c) => c.idx < course.idx && !player.splits.some((s) => s.cp === c.id)) : [];
		const lateCatchUp = course && furthestBefore && course.idx < furthestBefore.idx;
		if (missingBefore.length) {
			player.orderIssues.push({ cp: cpRef(course), before: missingBefore.map(cpRef), ms: split.ms });
			log(`${player.name} : CP ${course.idx} ${course.label} en ${fmt(ms)} — AVANT ${missingBefore.map((c) => "CP " + c.idx).join(", ")}`);
		} else {
			log(`${player.name} : CP ${split.idx || "?"} ${split.label} en ${fmt(ms)}${lateCatchUp ? " (CP sauté, revalidé)" : ""}`);
		}
	}

	// Arrivée : valide seulement si tous les CP du parcours ont été franchis, sinon disqualification.
	function recordFinish(ms) {
		player.finishMs = ms;
		player.missing = missingCheckpoints(player);
		player.dsq = player.missing.length > 0;
		player.status = finishedStatus(player);
		if (player.dsq) {
			log(`${player.name} ARRIVÉ en ${fmt(ms)} — DISQUALIFIÉ : ${player.missing.length} CP manquant(s) (${player.missing.map((c) => "CP " + c.idx).join(", ")})`);
		} else {
			log(`${player.name} ARRIVÉ en ${fmt(ms)} (${COURSE.length}/${COURSE.length} CP)`);
		}
	}

	socket.on("close", () => {
		if (player && player.socket === socket) {
			player.socket = null;
			player.connected = false;
			log(`${player.name} déconnecté`);
			notifyAdmins();
		}
	});
	socket.on("error", () => {});
});

// ------------------------------------------------------------------ Admin (HTTP + Server-Sent Events)

const adminClients = new Set();
let notifyPending = false;
function notifyAdmins() {
	if (notifyPending) return;
	notifyPending = true;
	setTimeout(() => {
		notifyPending = false;
		const data = `data: ${JSON.stringify(snapshot())}\n\n`;
		for (const res of adminClients) res.write(data);
	}, 50);
}
setInterval(notifyAdmins, 5000);

const adminPage = fs.readFileSync(path.join(__dirname, "admin.html"), "utf8");

const adminServer = http.createServer((req, res) => {
	const url = new URL(req.url, "http://localhost");
	if (ADMIN_KEY && url.searchParams.get("key") !== ADMIN_KEY) {
		res.writeHead(403, { "Content-Type": "text/plain; charset=utf-8" });
		res.end("Clé admin manquante ou invalide (?key=...)");
		return;
	}

	if (req.method === "GET" && url.pathname === "/") {
		res.writeHead(200, { "Content-Type": "text/html; charset=utf-8" });
		res.end(adminPage);
	} else if (req.method === "GET" && url.pathname === "/events") {
		res.writeHead(200, { "Content-Type": "text/event-stream", "Cache-Control": "no-cache", Connection: "keep-alive" });
		res.write(`data: ${JSON.stringify(snapshot())}\n\n`);
		adminClients.add(res);
		req.on("close", () => adminClients.delete(res));
	} else if (req.method === "POST" && url.pathname.startsWith("/api/")) {
		const actions = {
			start: () => startRace(url.searchParams.get("minutes") ?? 45),
			autoend: () => setAutoEnd(url.searchParams.get("on") === "1"),
			pause: pauseRace,
			resume: resumeRace,
			stop: stopRace,
			reset: resetRace,
		};
		const action = actions[url.pathname.slice(5)];
		const error = action ? action() : "Action inconnue.";
		res.writeHead(error ? 409 : 200, { "Content-Type": "text/plain; charset=utf-8" });
		res.end(error || "ok");
	} else {
		res.writeHead(404);
		res.end();
	}
});

// ------------------------------------------------------------------ Démarrage

function fmt(ms) {
	ms = Math.max(0, Math.floor(ms));
	const m = Math.floor(ms / 60000), s = Math.floor(ms / 1000) % 60;
	return `${String(m).padStart(2, "0")}:${String(s).padStart(2, "0")}.${String(ms % 1000).padStart(3, "0")}`;
}
function log(text) {
	console.log(`[${new Date().toLocaleTimeString("fr-FR")}] ${text}`);
}

function lanAddresses() {
	return Object.values(os.networkInterfaces()).flat()
		.filter((i) => i && i.family === "IPv4" && !i.internal)
		.map((i) => i.address);
}

function isServerAddress(address) {
	if (address === "127.0.0.1" || address === "::1") return true;
	return Object.values(os.networkInterfaces()).flat().some((i) => i && i.address === address);
}

gameServer.listen(GAME_PORT, "0.0.0.0", () => {
	log(`Serveur joueurs sur le port ${GAME_PORT}. Adresse(s) à donner aux joueurs :`);
	for (const ip of lanAddresses()) log(`    ${ip}:${GAME_PORT}`);
});
adminServer.listen(ADMIN_PORT, ADMIN_HOST, () => {
	const host = ADMIN_HOST === "0.0.0.0" ? "localhost" : ADMIN_HOST;
	log(`Page admin : http://${host}:${ADMIN_PORT}/${ADMIN_KEY ? "?key=" + ADMIN_KEY : ""}`);
});
