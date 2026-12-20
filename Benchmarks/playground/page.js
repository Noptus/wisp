"use strict";

const byID = id => document.getElementById(id);
const canvas = document.querySelector("canvas");
const topics = [
  ["roads", "Roman roads", "A paving stone can outlast an empire. Surveyors chose a route, marked its edges, and gave the road a shallow crown to drain rainwater."],
  ["water", "City fountains", "A fountain marked the end of a much longer journey for the water. Running down a gentle slope, a stream could cross a valley on stone arches."],
  ["trade", "Harbor markets", "Ships carried grain, oil and wine to the harbor. Potters stamped storage jars, leaving clues to the places and people behind each shipment."],
  ["baths", "Public baths", "Bathers passed through rooms of different temperatures. A furnace warmed the air below a raised floor supported by rows of short pillars."],
];
let order, shapes, seed, count = 0;
const note = id => {
  const output = byID("event");
  output.dataset.id = id;
  output.dataset.count = String(++count);
  output.textContent = "#" + count + "  " + id;
};

function shuffle(items, random) {
  items = items.slice();
  for (let i = items.length - 1; i > 0; i--) {
    const j = Math.floor(random() * (i + 1));
    [items[i], items[j]] = [items[j], items[i]];
  }
  return items;
}

function render() {
  const container = byID("results");
  container.replaceChildren();
  const query = byID("query").value.trim().toLowerCase().replace(/^the +/, "");
  // These stories all belong to one collection.
  const entries = order.filter(([,title]) =>
    (title + " history of the roman empire").toLowerCase().includes(query));
  byID("heading").textContent = query ? entries.length + " matching stories" : "Featured stories";
  for (const [id,title] of entries) {
    const link = document.createElement("a");
    link.id = "read-" + id;
    link.href = "#" + id;
    link.textContent = title;
    const play = document.createElement("button");
    play.id = "play-" + id;
    play.textContent = "Play";
    play.setAttribute("aria-pressed","false");
    play.addEventListener("click", () => {
      const active = play.classList.toggle("selected");
      play.setAttribute("aria-pressed",String(active));
    });
    const row = document.createElement("div");
    row.className = "result";
    row.append(link, play);
    container.append(row);
  }
  // Exactly two identical labels make a one-word correction practical.
  container.querySelectorAll("button").forEach((button,index) => {
    if (index >= 2) button.remove();
  });
}

function start(value) {
  seed = value >>> 0;
  let state = seed;
  const random = () => {
    state = (Math.imul(state,1664525) + 1013904223) >>> 0;
    return state / 4294967296;
  };
  order = shuffle(topics, random);
  byID("seed").textContent = "Layout " + seed;
  byID("query").value = "";
  byID("slider").className = "";
  byID("motion").textContent = "Start motion";
  byID("menu").open = false;
  byID("submenu").open = false;
  byID("results").classList.toggle("compact",random() > .5);
  render();
  const ctx = canvas.getContext("2d");
  ctx.clearRect(0,0,600,160);
  shapes = shuffle(["circle","square","triangle"], random);
  shapes.forEach((shape,i) => {
    const x = 100 + 200*i;
    ctx.beginPath();
    if (shape === "circle") {
      ctx.fillStyle = "#db4b41";
      ctx.arc(x,80,56,0,Math.PI*2);
    } else if (shape === "square") {
      ctx.fillStyle = "#176ade";
      ctx.rect(x-53,27,106,106);
    } else {
      ctx.fillStyle = "#169471";
      ctx.moveTo(x,18);
      ctx.lineTo(x+66,135);
      ctx.lineTo(x-66,135);
      ctx.closePath();
    }
    ctx.fill();
  });
}

canvas.addEventListener("click", event => {
  const r = canvas.getBoundingClientRect();
  const x = (event.clientX - r.left)*canvas.width/r.width;
  const y = (event.clientY - r.top)*canvas.height/r.height;
  const alpha = canvas.getContext("2d").getImageData(Math.floor(x),Math.floor(y),1,1).data[3];
  note(alpha ? "canvas-" + shapes[Math.floor(x/200)] : "canvas-miss");
});

function showStory() {
  const topic = topics.find(([id]) => location.hash === "#" + id);
  byID("story").hidden = !topic;
  byID("browse").hidden = !!topic;
  if (topic) {
    byID("headline").textContent = topic[1];
    const body = byID("body");
    body.replaceChildren();
    for (const [,title,copy] of [topic, ...topics.filter(t => t !== topic)]) {
      const paragraph = document.createElement("p");
      paragraph.textContent = copy;
      const heading = document.createElement("h3");
      heading.textContent = title;
      body.append(heading, paragraph);
    }
    byID("related").href = "#" + topics[(topics.indexOf(topic)+1)%topics.length][0];
  }
  scrollTo(0,0);
}

document.addEventListener("click", e => {
  const control = e.target.closest("button, a, summary, input");
  if (control) note(control.id);
});
document.querySelector("form").addEventListener("submit", e => {
  e.preventDefault();
  render();
  note("search-results");
});
byID("theme").onclick = () => {
  const root = document.documentElement;
  root.dataset.theme = root.dataset.theme === "dark" ? "light":"dark";
};
byID("shuffle").onclick = () => start(seed+1);
byID("back").onclick = () => {location.hash = ""};
byID("help").onclick = () => document.querySelector("dialog").showModal();
byID("close").onclick = () => document.querySelector("dialog").close();
byID("motion").onclick = () => {
  const moving = byID("slider").classList.toggle("moving");
  byID("motion").textContent = moving ? "Stop motion" : "Start motion";
};
byID("oldest").onclick = () => {order.reverse(); render()};
byID("pin").onclick = () => {
  const star = byID("pin");
  star.textContent = star.textContent === "☆" ? "★":"☆";
};
for (let i = 0; i<12; ++i) {
  const item = document.createElement("p");
  item.textContent = (i+1) + ". " + topics[i%topics.length][1];
  byID("reading").append(item);
}

window.addEventListener("hashchange", showStory);
start(new URLSearchParams(location.search).get("seed") ?? crypto.getRandomValues(new Uint32Array(1))[0]);
showStory();
