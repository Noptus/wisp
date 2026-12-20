// Test-only adapter injected into the local, ephemeral WebKit view.
(() => {
  const page = document;
  const results = () => [...page.querySelectorAll(".result a")];
  const box = node => {
    const {x,y,width,height} = node.getBoundingClientRect();
    return {x,y,width,height};
  };
  const id = name => page.getElementById(name);
  const event = id("event");
  const hit = (x,y) => page.elementFromPoint(x,y);
  const record = () => ({key:event.dataset.id, n:Number(event.dataset.count || 0)});
  window.testPage = {
    begin(seed) {
      start(seed);
      return results().map(node => node.id);
    },
    visible() {
      const out = [];
      for (const node of page.querySelectorAll("button, a, input, summary")) {
        const {x,y,width,height} = box(node);
        if (!width || !height || node.disabled || hit(x+width/2,y+height/2)!==node) continue;
        const role = {A:"AXLink",INPUT:"AXTextField"}[node.tagName] || "AXButton";
        const name = node.getAttribute("aria-label") || node.innerText;
        out.push({role,name,x,y,width,height});
      }
      return out;
    },
    // Recheck identity, bounds, enabled state and occlusion just before dispatch.
    activate(x,y,move) {
      const node = hit(x,y);
      if (!node || node.disabled) return "blocked";
      const before = box(node);
      const old = record();
      if (move) node.classList.toggle("shift");
      const after = box(node);
      if (hit(x,y)!==node || node.disabled || !node.isConnected ||
          Math.hypot(after.x-before.x,after.y-before.y)>=4) return "blocked";
      if (node.tagName==="INPUT") node.focus();
      node.dispatchEvent(new MouseEvent("click", {
        clientX:x, clientY:y, bubbles:true, cancelable:true, view:window
      }));
      const updated = record();
      return updated.n>old.n ? updated.key:"no event";
    },
    // Identify the blue square in canvas pixels without querying its hidden coordinates.
    square() {
      const canvas = page.querySelector("canvas");
      const rect = box(canvas);
      const data = canvas.getContext("2d").getImageData(0,0,canvas.width,canvas.height).data;
      let sx=0, sy=0, n=0;
      for (let i=0; i<data.length; i+=4) {
        if (data[i+2]>200 && data[i]<60 && data[i+3]===255) {
          sx+=(i/4)%canvas.width;
          sy+=Math.floor(i/4/canvas.width);
          n++;
        }
      }
      if (!n) throw Error("No blue pixels");
      return [rect.x+sx/n*rect.width/canvas.width, rect.y+sy/n*rect.height/canvas.height];
    },
    disabled() {
      const n = record().n;
      id("unavailable").click();
      return record().n===n;
    },
    submitted() {
      return id("heading").textContent === "4 matching stories";
    },
    scrolled() {
      const region = id("reading");
      region.scrollTop=500;
      return region.scrollTop>0;
    },
    comments() {
      const title = page.querySelector("#story h2");
      title.scrollIntoView();
      const bounds = box(title);
      return scrollY>0 && bounds.y>=0 && bounds.y<innerHeight;
    },
    reordered() {
      const links=results();
      return links.map(node => node.id);
    },
    current() {
      if (id("story").hidden) return "collection";
      return "read-"+location.hash.slice(1);
    }
  };
})();
