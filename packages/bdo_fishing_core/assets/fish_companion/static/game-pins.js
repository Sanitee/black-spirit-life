/* Local game favorites: all file access stays in the native host. */
(() => {
  let zone = null, trigger = null, slots = null, listing = null, chosen = null;
  let pop = null, observer = null, frame = 0, epoch = 0, serial = 0, name = "", busy = false, reuseControls = null, helpState = null;
  let applyMode = "closed-game", resumeAction = "reload";
  const waiting = new Map();
  const esc = value => escapeHtml(String(value ?? ""));
  const closeIcon = '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="m7 7 10 10M17 7 7 17"/></svg>';
  const actions = (yes, key) => `<div class="gp-actions"><button type="button" class="gp-cancel" data-gp="cancel">Cancel</button><button type="button" class="gp-primary" data-gp="${key}">${yes}</button></div>`;
  function native(action, extra = {}) {
    if (window.top !== window || !window.chrome?.webview?.postMessage) return Promise.reject({code:"native",message:"Open Fish Map in Black Spirit Life to save a pin."});
    const requestId = `pin-${Date.now()}-${++serial}`;
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => {waiting.delete(requestId);reject({code:"timeout",message:"This is taking too long. Open the pin list again."});}, 20000);
      waiting.set(requestId,{resolve,reject,timer});
      window.chrome.webview.postMessage("bsl:game-pins:" + JSON.stringify({requestId,action,rgb:Number(zone.rgb),maskRevision:state.data?.fishingRegionLayer?.revision,applyMode,...extra}));
    });
  }
  window.addEventListener("bsl-game-pin-response", event => {
    const response = event.detail, pending = waiting.get(response?.requestId);
    if (!pending) return;
    waiting.delete(response.requestId);clearTimeout(pending.timer);
    if (response.ok) pending.resolve(response.result);
    else pending.reject({code:response.code,message:response.error || "Could not finish this pin action."});
  });
  function current(id) {return id === epoch && trigger?.isConnected && state.selectedZone?.rgb === zone?.rgb;}
  function position() {
    frame = 0;if (!pop?.isConnected || !trigger?.isConnected) return;
    const parent = pop.parentElement, bounds = parent.getBoundingClientRect(), scale = bounds.width / parent.offsetWidth || 1;
    const anchor = slots && !slots.hidden ? slots : trigger, a = anchor.getBoundingClientRect(), target = chosen && slots?.querySelector(`[data-game-slot="${chosen.id}"]`), t = (target || trigger).getBoundingClientRect();
    const width = pop.offsetWidth, height = pop.offsetHeight, maxWidth = parent.clientWidth, maxHeight = parent.clientHeight;
    pop.dataset.scroll=String(pop.scrollHeight>pop.clientHeight+1);
    const left = Math.max(8,Math.min((a.right-bounds.left)/scale-width,maxWidth-width-8));
    let top=(a.bottom-bounds.top)/scale+8, above=false;
    if(top+height>maxHeight-8){top=(a.top-bounds.top)/scale-height-8;above=true;}
    top=Math.max(8,Math.min(top,maxHeight-height-8));
    pop.style.left=left+"px";pop.style.top=top+"px";pop.dataset.side=above?"above":"below";
    pop.style.setProperty("--gp-arrow",Math.max(16,Math.min((t.left+t.width/2-bounds.left)/scale-left-4,width-24))+"px");
  }
  function schedule() {if(!frame) frame=requestAnimationFrame(position);}
  function closePopup(focus = true) {
    if(frame)cancelAnimationFrame(frame);frame=0;observer?.disconnect();observer=null;
    pop?.remove();pop=null;helpState=null;
    if(focus){const button=chosen && slots?.querySelector(`[data-game-slot="${chosen.id}"]`);(button || trigger)?.focus();}
  }
  function close() {
    ++epoch;busy=false;reuseControls=null;applyMode="closed-game";resumeAction="reload";closePopup(false);if(slots)slots.hidden=true;trigger?.setAttribute("aria-expanded","false");listing=null;chosen=null;
  }
  function popup(title, content, focusSelector) {
    closePopup(false);
    const parent=els["page-map"];
    pop=document.createElement("section");pop.id="gamePinPopup";pop.className="game-pin-popup";pop.setAttribute("role","dialog");pop.setAttribute("aria-labelledby","gamePinTitle");
    pop.innerHTML=`<header><span class="gp-symbol">${locationSuggestionIcon()}</span><h3 id="gamePinTitle">${esc(title)}</h3><button type="button" class="gp-help" data-gp="help" aria-label="Pin help" aria-expanded="false">?</button><button type="button" class="gp-close" data-gp="cancel" aria-label="Close">${closeIcon}</button></header><div class="gp-body">${content}</div>`;
    parent.append(pop);pop.addEventListener("click", click);pop.addEventListener("keydown", keydown);
    observer=new ResizeObserver(schedule);observer.observe(parent);observer.observe(pop);observer.observe(trigger);if(slots&&!slots.hidden)observer.observe(slots);
    position();if(focusSelector)pop.querySelector(focusSelector)?.focus();
  }
  function help() {
    if(!pop || helpState)return;
    const body=pop.querySelector(".gp-body"),title=pop.querySelector("h3"),button=pop.querySelector(".gp-help");
    helpState={body,title:title.textContent,focus:document.activeElement};body.hidden=true;
    title.textContent="Pin help";button.setAttribute("aria-expanded","true");
    const detail=document.createElement("div");detail.className="gp-body gp-help-body";
    detail.innerHTML='<ol class="gp-steps"><li>Go to character selection.</li><li>Save the pin here.</li><li>Enter BDO.</li><li>Check M → Find NPCs → Favorites.</li></ol><p class="gp-note">If unchanged, restart BDO.</p><div class="gp-actions"><button type="button" class="gp-primary" data-gp="help-back">Done</button></div>';
    pop.append(detail);position();detail.querySelector("button").focus();
  }
  function backFromHelp() {
    if(!helpState)return;
    const previous=helpState;helpState=null;pop.querySelector(".gp-help-body")?.remove();previous.body.hidden=false;
    pop.querySelector("h3").textContent=previous.title;pop.querySelector(".gp-help").setAttribute("aria-expanded","false");
    position();if(previous.focus?.isConnected)previous.focus.focus();
  }
  function errorView(error, action = "reload") {
    busy=false;
    const instruction=error.code==="game-open";
    if(instruction){
      resumeAction=action;
      popup("At character selection?",'<div class="gp-actions"><button type="button" class="gp-cancel" data-gp="cancel-selection">Cancel</button><button type="button" class="gp-primary" data-gp="continue-selection">Continue</button></div>',"[data-gp=cancel-selection]");return;
    }
    popup("Could not load pins",`<p class="gp-message" role="alert">${esc(error.message)}</p><div class="gp-actions"><button type="button" class="gp-cancel" data-gp="cancel">Close</button><button type="button" class="gp-primary" data-gp="reload">Try again</button></div>`,"[data-gp=reload]");
  }
  async function load(accountId, chooseAccount = false) {
    const id=epoch;busy=true;
    if(chooseAccount || (accountId && listing?.accountId!==accountId))applyMode="closed-game";
    slots.hidden=true;trigger.setAttribute("aria-expanded","false");
    popup("Saved pins",'<p class="gp-message" role="status">Loading…</p>');
    try {
      const result=await native("list",{...(accountId?{accountId}:{}),...(chooseAccount?{chooseAccount:true}:{})});if(!current(id))return;busy=false;
      if(!result.accountId){
        const lists=result.accounts.map(a=>{
          const names=(a.names || []).map(value=>String(value).trim() || "Unnamed pin"),count=a.count || names.length;
          const first=names.slice(0,2).join(" · ") || "Saved pins";
          const second=(names.slice(2,4).join(" · ") || `${count} saved ${count===1?"pin":"pins"}`)+(count>4?` · +${count-4}`:"");
          return `<button type="button" data-account="${esc(a.id)}" aria-label="${esc(names.join(", ") || first)}"><strong>${esc(first)}</strong><small>${esc(second)}</small></button>`;
        }).join("");
        popup("Your saved pins",`<div class="gp-account-list">${lists}</div>${result.unreadableCount?'<p class="gp-note">Another saved list could not be read.</p>':''}`,"[data-account]");return;
      }
      listing=result;chosen=null;name=result.suggestedName || "Fish spot";
      closePopup(false);
      if(!result.slots.length){popup("No saved pins",'<p class="gp-message">Save a favorite in BDO first, then try again.</p><div class="gp-actions"><button type="button" class="gp-primary" data-gp="reload">Try again</button></div>');return;}
      slots.innerHTML=result.slots.map(slot=>`<button type="button" data-game-slot="${slot.id}" title="${esc(slot.name)}" aria-pressed="false">${esc(slot.name || "Unnamed")}</button>`).join("");slots.hidden=false;trigger.setAttribute("aria-expanded","true");
      if(result.canChooseOther){const other=document.createElement("button");other.type="button";other.className="game-pin-account";other.dataset.gp="other-pins";other.textContent="Other pins";slots.append(other);}
      if(result.canRestore){const undo=document.createElement("button");undo.type="button";undo.className="game-pin-undo";undo.dataset.gp="ask-restore";undo.textContent="Undo last pin";slots.append(undo);}
      slots.querySelector("button")?.focus();
      if(result.mapPoint && !state.pendingMapLocation)showPin(result.mapPoint.x,result.mapPoint.y);
      if(result.remembered===false)showToast("Could not remember these pins");
    }catch(error){if(current(id)){if(error.code==="account")listing=null;errorView(error);}}
  }
  function confirmation(slot) {
    chosen=listing.slots.find(s=>s.id===slot);if(!chosen)return;
    slots.querySelectorAll("[data-game-slot]").forEach(button=>button.setAttribute("aria-pressed",String(Number(button.dataset.gameSlot)===slot)));
    popup(`Replace ${chosen.name || "this pin"}?`,actions("Replace","rename"),".gp-cancel");
  }
  function rename() {
    popup("Pin name",`<label class="gp-name"><input id="gamePinName" aria-label="Pin name" maxlength="10" value="${esc(name)}" autocomplete="off" spellcheck="false" aria-describedby="gamePinCount"><small id="gamePinCount">${name.length}/10</small></label>${actions("Save","save")}`,"#gamePinName");
    const input=pop.querySelector("input");input.select();
    input.addEventListener("input",()=>{name=input.value;pop.querySelector("#gamePinCount").textContent=name.length+"/10";pop.querySelector("[data-gp=save]").disabled=!name.trim();});
  }
  async function save() {
    if(busy||!chosen||!name.trim())return;const id=epoch;busy=true;
    pop.querySelectorAll("button,input").forEach(n=>n.disabled=true);
    try{
      const result=await native("save",{accountId:listing.accountId,revision:listing.revision,slotId:chosen.id,name:name.trim()});if(!current(id))return;
      busy=false;listing.revision=result.revision;listing.canRestore=result.canRestore;
      const slot=listing.slots.find(s=>s.id===chosen.id);slot.name=name.trim();const button=slots.querySelector(`[data-game-slot="${chosen.id}"]`);if(button){button.textContent=slot.name;button.title=slot.name;}
      popup("Pin saved",'<div class="gp-actions"><button type="button" class="gp-cancel" data-gp="restore">Undo</button><button type="button" class="gp-primary" data-gp="cancel">Done</button></div>',".gp-primary");
    }catch(error){if(current(id))errorView(error,"save");}
  }
  async function restore() {
    if(busy||!listing)return;busy=true;const id=epoch;
    pop?.querySelectorAll("button").forEach(n=>n.disabled=true);
    try {await native("restore",{accountId:listing.accountId,revision:listing.revision});if(!current(id))return;busy=false;await load(listing.accountId);showToast("Previous pin restored");}catch(error){if(current(id))errorView(error,"restore");}
  }
  function click(event) {
    const account=event.target.closest("[data-account]");if(account){if(!busy)void load(account.dataset.account);return;}
    const slot=event.target.closest("[data-game-slot]");if(slot){confirmation(Number(slot.dataset.gameSlot));return;}
    const action=event.target.closest("[data-gp]")?.dataset.gp;
    if(action==="cancel"){if(helpState)backFromHelp();else if(!busy)closePopup();}
    else if(action==="reload"){void load(listing?.accountId);}
    else if(action==="other-pins"){if(!busy)void load(undefined,true);}
    else if(action==="rename")rename();
    else if(action==="save")void save();
    else if(action==="continue-selection"){applyMode="character-selection";if(resumeAction==="save")void save();else if(resumeAction==="restore")void restore();else void load(listing?.accountId);}
    else if(action==="cancel-selection"){if(resumeAction==="save")rename();else closePopup();}
    else if(action==="restore")void restore();
    else if(action==="help"){if(helpState)backFromHelp();else help();}
    else if(action==="help-back")backFromHelp();
    else if(action==="ask-restore")popup("Restore previous pin?",actions("Restore","restore"),".gp-cancel");
  }
  function keydown(event) {
    if(event.key==="Escape"&&(helpState||!busy)){event.preventDefault();event.stopPropagation();if(helpState)backFromHelp();else closePopup();return;}
    if(event.key==="Enter"&&event.target.id==="gamePinName"){event.preventDefault();void save();}
    if(event.key==="Tab"){
      const all=[...pop.querySelectorAll("button,input")].filter(n=>!n.disabled&&n.getClientRects().length),first=all[0],last=all.at(-1);
      if(event.shiftKey&&event.target===first){event.preventDefault();last.focus();}else if(!event.shiftKey&&event.target===last){event.preventDefault();first.focus();}
    }
  }
  document.addEventListener("pointerdown",event=>{if(!busy&&pop&&!pop.contains(event.target)&&!slots?.contains(event.target)&&event.target!==trigger&&!trigger?.contains(event.target))closePopup(false);});
  document.addEventListener("keydown",event=>{if(event.key==="Escape"&&!pop&&slots&&!slots.hidden){slots.hidden=true;trigger?.setAttribute("aria-expanded","false");trigger?.focus();}});
  window.addEventListener("resize",()=>{if(pop)schedule();});
  document.addEventListener("scroll",()=>{if(pop)schedule();},true);
  window.BslGamePins={
    header:()=>`<button type="button" class="drawer-game-pin" aria-label="Save location in BDO" aria-expanded="false">${locationSuggestionIcon()}</button>`,
    hasOpenControlsFor(rgb){return trigger?.isConnected && zone?.rgb===Number(rgb) && Boolean(pop || (slots && !slots.hidden));},
    beforeRender(next){reuseControls=this.hasOpenControlsFor(next.rgb)?{trigger,slots}:null;},
    bindDrawer(next){
      if(reuseControls && zone?.rgb===next.rgb){
        const fresh=els.spotDrawer.querySelector(".drawer-game-pin");
        if(fresh)fresh.replaceWith(reuseControls.trigger);
        trigger=reuseControls.trigger;slots=reuseControls.slots;trigger.closest(".drawer-header")?.append(slots);zone=next;reuseControls=null;schedule();return;
      }
      close();zone=next;trigger=els.spotDrawer.querySelector(".drawer-game-pin");if(!trigger)return;
      slots=document.createElement("div");slots.className="game-pin-slots";slots.hidden=true;slots.setAttribute("role","group");slots.setAttribute("aria-label","Saved BDO pins");trigger.closest(".drawer-header").append(slots);
      slots.addEventListener("click",click);
      trigger.addEventListener("click",()=>{if(busy)return;if(!slots.hidden){close();trigger.focus();}else{++epoch;void load();}});
    },close,
  };
})();
