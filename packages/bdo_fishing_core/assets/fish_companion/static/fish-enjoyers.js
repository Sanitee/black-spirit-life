// Optional calendar overlay. Keep the existing calendar and personal sale editor
// authoritative. The host accepts day totals, never catches or journal entries.
window.FishEnjoyers = (() => {
  const icons = {
    "UsersRound": "<svg viewBox=\"0 0 24 24\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><path d=\"M18 21a8 8 0 0 0-16 0\" /><circle cx=\"10\" cy=\"8\" r=\"5\" /><path d=\"M22 20c0-3.37-2-6.5-4-8a5 5 0 0 0-.45-8.3\" /></svg>",
    "Check": "<svg viewBox=\"0 0 24 24\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><path d=\"M20 6 9 17l-5-5\" /></svg>",
    "LockKeyhole": "<svg viewBox=\"0 0 24 24\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><circle cx=\"12\" cy=\"16\" r=\"1\" /><rect x=\"3\" y=\"10\" width=\"18\" height=\"12\" rx=\"2\" /><path d=\"M7 10V7a5 5 0 0 1 10 0v3\" /></svg>",
    "UserRoundPlus": "<svg viewBox=\"0 0 24 24\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><path d=\"M2 21a8 8 0 0 1 13.292-6\" /><circle cx=\"10\" cy=\"8\" r=\"5\" /><path d=\"M19 16v6\" /><path d=\"M22 19h-6\" /></svg>",
    "Ticket": "<svg viewBox=\"0 0 24 24\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><path d=\"M2 9a3 3 0 0 1 0 6v2a2 2 0 0 0 2 2h16a2 2 0 0 0 2-2v-2a3 3 0 0 1 0-6V7a2 2 0 0 0-2-2H4a2 2 0 0 0-2 2Z\" /><path d=\"M13 5v2\" /><path d=\"M13 17v2\" /><path d=\"M13 11v2\" /></svg>",
    "X": "<svg viewBox=\"0 0 24 24\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><path d=\"M18 6 6 18\" /><path d=\"m6 6 12 12\" /></svg>",
    "Clock3": "<svg viewBox=\"0 0 24 24\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><circle cx=\"12\" cy=\"12\" r=\"10\" /><path d=\"M12 6v6h4\" /></svg>",
    "UserRoundCheck": "<svg viewBox=\"0 0 24 24\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><path d=\"M2 21a8 8 0 0 1 13.292-6\" /><circle cx=\"10\" cy=\"8\" r=\"5\" /><path d=\"m16 19 2 2 4-4\" /></svg>",
    "ArrowRight": "<svg viewBox=\"0 0 24 24\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><path d=\"M5 12h14\" /><path d=\"m12 5 7 7-7 7\" /></svg>",
    "ChevronLeft": "<svg viewBox=\"0 0 24 24\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><path d=\"m15 18-6-6 6-6\" /></svg>"
};
  const colours = ['#f3adc1','#85dece','#adc8ff','#f4c989','#ceadff','#c6df92'];
  const swatches = ['Rose','Mint','Sky','Honey','Lilac','Leaf'];
  const messages = {
    rate:'Please wait a few minutes before trying again.',
    limit:'You can connect with up to five friends.',
    invalid:'That code is invalid, used or expired.',
    expired:'That invitation has expired.',
    pending:'Finish or cancel the open invitation first.',
    duplicate:'You are already connected.',
    date:'Check the date on this PC.',
    invalid_days:'Check the dates and amounts in your sales.',
    session:'Calendar sign-in failed. Please reopen Fish Map.',
    storage:'Windows could not open your calendar settings.',
    offline:'Couldn’t sync. Your own calendar is still available.'
  };
  const page = document.querySelector('#page-calendar');
  const content = page.querySelector('.calendar-content');
  const heading = page.querySelector('.calendar-heading');
  const rod = document.querySelector('#profileButton');
  const top = document.createElement('div');
  const panel = document.createElement('div');
  const report = document.createElement('div');
  const divider = document.createElement('div');
  const pendingCalls = new Map();
  let serial = 0, mode = '', anchor, selection, editing;
  let friends = [], pending = [], prefs = {}, code, issue, saving = false;
  let loaded = false, timer, dirty = false, syncing = false, active = false;
  const dates = date => localDateTimeParts(date).date;
  const people = () => ['you', ...friends.map(f => f.id)];
  const label = id => escapeHtml(id === 'you' ? 'You' : prefs[id].name);
  const kind = id => id === 'you' ? 'cp-you' : 'cp-friend';
  const tone = id => `style="--cp-${id === 'you'?'you':'friend'}:${colours[prefs[id].colour]}"`;
  const dot = id => `<i class="cp-dot ${kind(id)}" aria-hidden="true"></i>`;
  const amount = n => n == null ? '<span class="cp-empty">—</span>' : calendarAmount(n);
  const coin = (id,n) => `<div data-name="${id}" class="cp-person ${kind(id)}" ${tone(id)}>${dot(id)}<span class="cp-name">${label(id)}</span>${amount(n)}</div>`;
  const current = () => page.classList.contains('is-active');

  window.addEventListener('bsl-calendar-response', ({detail}) => {
    pendingCalls.get(detail?.requestId)?.(detail);
  });
  function call(action, args = {}) {
    const host = window.chrome?.webview;
    if (!host) return Promise.resolve({error:'offline'});
    return new Promise(resolve => {
      const requestId = ++serial;
      const done = result => {
        clearTimeout(timeout);
        pendingCalls.delete(requestId);
        resolve(result);
      };
      const timeout = setTimeout(() => done({error:'offline'}), 34000);
      pendingCalls.set(requestId,done);
      try {
        host.postMessage('bsl:fish-calendar:' + JSON.stringify({requestId,action,...args}));
      } catch { done({error:'offline'}); }
    });
  }

  function daily(entries) {
    const totals = {};
    for (const {key, amount} of entries) totals[key] = (totals[key] ?? 0) + amount;
    return totals;
  }
  function save() {
    call('prefs',{prefs}).then(r => {if(r.error) showToast(messages[r.error],true);});
  }
  function update(result) {
    const before = JSON.stringify([friends,pending,issue,code]);
    issue = result.error;
    if (issue) {
      // Never retain another player's totals when access cannot be checked.
      if (['offline','storage','session'].includes(issue)) {
        friends = friends.map(f => ({...f,days:null}));
        pending = []; code = null;
      }
    } else {
      friends = result.friends;
      pending = result.pending;
      code = result.code;
      const previous = {...result.prefs,...prefs};
      prefs = {};
      const used = new Set();
      for (const id of people()) {
        const saved = previous[id] ?? {};
        let colour = saved.colour;
        if (!Number.isInteger(colour) || !colours[colour] || used.has(colour)) {
          colour = colours.findIndex((_,i) => !used.has(i));
        }
        used.add(colour);
        const name = typeof saved.name === 'string' && saved.name.trim() ?
          saved.name.trim().slice(0,24) : 'Friend ' + id.slice(-4).toUpperCase();
        prefs[id] = {colour,name,visible:saved.visible !== false};
      }
      if ((friends.length || result.prefs) && JSON.stringify(result.prefs) !== JSON.stringify(prefs)) save();
    }
    const changed = before !== JSON.stringify([friends,pending,issue,code]);
    manage.classList.toggle('cp-notify',pending.some(p => p.type === 'request'));
    if (!changed) return;
    if (editing && !people().includes(editing.id)) finish(false);
    if (!editing && current()) renderSalesCalendar();
    if (mode === 'code' || mode === 'sent' || mode === 'request') {
      const open = pending.find(p => p.id === selection);
      show(open?.type || 'friends',open?.id);
    } else if (mode === 'friends' && !editing) show();
    else if (selection && !people().includes(selection) && ['palette','remove'].includes(mode)) close();
  }
  function schedule() {
    clearTimeout(timer);
    if (!active && !dirty && !issue) return;
    const wait = issue ? 60000 : pending.length ? 4000 : 30000;
    if (pending.length || dirty || current()) timer = setTimeout(refresh,wait);
  }
  async function refresh() {
    if (syncing || saving) return;
    syncing = true;
    clearTimeout(timer);
    const send = dirty && loaded && friends.length > 0;
    dirty = false;
    const result = await (send ? call('sync',{days:daily(calendarSaleEntries())}) : call('status'));
    if (result.error) {
      dirty ||= send;
    } else {
      active = !!(result.friends.length || result.pending.length);
      dirty ||= loaded && result.needsSync;
    }
    update(result);
    syncing = false;
    if (dirty && !issue) return refresh();
    schedule();
  }
  function sessionsLoaded() {
    loaded = true;
    dirty = true;
    refresh();
  }
  async function command(action, args) {
    if (saving) return;
    saving = true;
    panel.setAttribute('aria-busy','true');
    const result = await call(action,args);
    saving = false;
    panel.removeAttribute('aria-busy');
    if (result.error) {
      if (mode) {
        const status = panel.querySelector('[role=status]');
        if (status) {status.hidden=false;status.textContent=messages[result.error]||messages.offline;}
      }
      if (['expired','pending'].includes(result.error)) refresh();
      schedule();
      return;
    }
    active = !!(result.friends.length || result.pending.length);
    update(result);
    if (mode) {
      const next = pending.find(p => p.type === (action==='invite'?'code':'sent'));
      if (next && (action==='invite'||action==='join')) show(next.type,next.id);
      else show();
    }
    if (loaded && (dirty || result.needsSync)) {dirty=true;refresh();}
    else schedule();
  }

  function chip(id) {
    const name=label(id), off=!prefs[id].visible;
    const text = id==='you' ? '<span class="cp-chip cp-you"><span class="cp-name">You</span></span>' :
      `<button type="button" class="cp-chip cp-friend cp-toggle" data-cp="toggle" data-name="${id}" aria-pressed="${!off}" aria-label="${off?'Show':'Hide'} ${name}’s sales" aria-description="Right-click to rename" aria-keyshortcuts="Shift+F10"><span class="cp-name">${name}</span></button>`;
    return `<div class="cp-player${off?' cp-off':''}" ${tone(id)}><button type="button" class="cp-pick" data-pick="${id}" aria-label="${name} · change colour" aria-description="Right-click to change colour" aria-keyshortcuts="Shift+F10" aria-haspopup="dialog" aria-expanded="false">${dot(id)}</button>${text}</div>`;
  }
  function draw(entries) {
    top.hidden = !current();
    page.classList.toggle('cp-connected',!!friends.length);
    report.hidden = divider.hidden = true;
    report.replaceChildren();
    if (!friends.length) return;
    const mine = daily(entries), selected=state.calendarDay, key=dates(selected);
    const weekly=state.calendarView==='week';
    const visible = [{id:'you',days:mine},...friends.filter(f=>prefs[f.id].visible)];
    content.classList.toggle('cp-sharing',visible.length>1);
    els.calendarTotals.setAttribute('aria-label','People on this calendar');
    els.calendarTotals.innerHTML = `<div class="cp-pair">${people().map(chip).join('')}</div>`;
    for(const cell of els.calendarDays.children) {
      const d=cell.dataset.calendarDay;
      const values=[], labels=[];
      visible.forEach(({id,days},i)=>{
        const value=days?.[d];
        if(value==null)return;
        values.push(`<span class="cp-value ${kind(id)}" style="grid-row:${i+1};--cp-${id==='you'?'you':'friend'}:${colours[prefs[id].colour]}">${dot(id)}<span>${silver(value)}</span></span>`);
        labels.push((id==='you'?'You':prefs[id].name)+' '+number(value)+' silver');
      });
      if(!values.length)continue;
      cell.classList.add('has-sales');
      cell.querySelector('.calendar-day-received')?.remove();
      cell.insertAdjacentHTML('beforeend',`<span class="cp-values">${values.join('')}</span>`);
      if(cell.classList.contains('is-outside'))labels.push('Outside displayed month');
      cell.setAttribute('aria-label',[calendarDayLabel.format(new Date(d+'T12:00:00')),...labels].join(', '));
    }
    if(weekly) {
      report.hidden=false;
      const range=calendarWeekRange(selected), start=dates(range.start),end=dates(range.end);
      const totals = visible.map(({id,days,start:first})=>{
        if (!days || first>end) return null;
        return Object.entries(days).reduce((sum,[day,value])=>day>=start&&day<=end?sum+value:sum,0);
      });
      let difference='';
      if(visible.length===2 && !totals.includes(null)) {
        const [a,b]=totals, lead=visible[a>b?0:1].id;
        // Don't compare a partial first week against seven personal days.
        if(visible[1].start<=start || !Object.keys(mine).some(d=>d>=start && d<visible[1].start)) {
          difference=a===b?'<span class="cp-gap">Same total</span>':`<span class="cp-gap"><b class="${kind(lead)}" ${tone(lead)}>${label(lead)}</b> earned <strong class="${kind(lead)}" ${tone(lead)}>${silver(Math.abs(a-b))}</strong> more</span>`;
        }
      }
      report.innerHTML=`<div class="cp-caption"><h3>Weekly sales</h3>${difference}</div><div class="cp-totals">${visible.map(({id},i)=>coin(id,totals[i])).join('')}</div>`;
      els.calendarDayTitle.classList.remove('is-week');
      els.calendarDayTitle.setAttribute('aria-label',calendarDayLabel.format(selected));
      els.calendarDayTitle.innerHTML=`<span class="calendar-date-weekday">${calendarWeekdayLabel.format(selected)}</span><span class="calendar-date-number">${selected.getDate()}</span><span class="calendar-date-month">${calendarDetailMonth.format(selected)}</span>`;
      const sales=entries.filter(e=>e.key===key);
      content.dataset.calendarDaySales=String(sales.length);
      els.calendarDaySales.innerHTML=sales.length?`<ol class="calendar-sale-list">${sales.map(calendarSaleRow).join('')}</ol>`:'<p class="calendar-empty">No sales recorded</p>';
      for(const text of page.querySelectorAll('.calendar-week-cell-heading span')){
        text.innerHTML=`<span class="cp-full-day">${text.textContent}</span><span class="cp-short-day">${text.textContent.slice(0,3)}</span>`;
      }
    }
    divider.hidden = mine[key]==null || visible.length<2;
    const handle=page.querySelector('.calendar-day-total');
    handle.hidden=!visible.some(p=>p.days?.[key]!=null);
    handle.innerHTML=handle.hidden?'':`<div class="cp-breakdown">${visible.map(({id,days})=>coin(id,days?.[key])).join('')}</div>`;
    if(mine[key]==null&&!handle.hidden)els.calendarDaySales.innerHTML='';
  }

  top.className='cp-actions';
  top.hidden=true;
  top.innerHTML=`<button class="cp-manage" type="button" aria-label="Fish Enjoyers" aria-haspopup="dialog" aria-expanded="false">${icons.UsersRound}</button>`;
  const manage=top.firstElementChild;
  panel.className='cp-pop';
  panel.hidden=true;
  panel.setAttribute('role','dialog');
  heading.append(panel);
  report.className='cp-week-report';
  report.hidden=true;
  page.querySelector('.calendar-board').after(report);
  divider.className='cp-catch';
  divider.hidden=true;
  divider.textContent='Your catch';
  page.querySelector('#calendarDaySales').before(divider);
  content.dataset.comparison='dots';

  function positionPanel() {
    if(panel.hidden)return;
    const rect=heading.getBoundingClientRect();
    const from=anchor?.isConnected ? anchor : top;
    const bounds=from.getBoundingClientRect(), scale=rect.width/heading.offsetWidth||1;
    const palette=mode==='palette';
    const target=((palette?bounds.left:bounds.right)-rect.left)/scale-(palette?8:panel.offsetWidth*.85);
    panel.style.left=Math.max(0,Math.min(target,heading.clientWidth-panel.offsetWidth))+'px';
    const below=(bounds.bottom-rect.top)/scale+6;
    const above=(bounds.top-rect.top)/scale-panel.offsetHeight-6;
    const nearBottom=bounds.bottom+(panel.offsetHeight+6)*scale>window.innerHeight;
    panel.style.top=Math.max(palette&&nearBottom?above:below,top.parentElement===heading?heading.offsetHeight+6:-8)+'px';
  }
  function place() {
    top.hidden=!current();
    if(top.hidden){close();return;}
    if(rod?.getClientRects().length) {
      if(top.nextElementSibling!==rod) rod.before(top);
    } else if(top.parentElement!==heading) heading.insertBefore(top,panel);
    positionPanel();
  }
  function close() {
    panel.hidden=true;
    manage.setAttribute('aria-expanded','false');
    anchor?.setAttribute('aria-expanded','false');
    selection=anchor=null;
    mode='';
    panel.replaceChildren();
  }
  const action=(op,text,glyph,id='')=>`<button type="button" class="cp-command" data-cp="${op}" data-id="${id}">${glyph?icons[glyph]:''}${text}</button>`;
  function show(view='friends',id) {
    close();
    mode=view;
    selection=id;
    const title={friends:'Fish Enjoyers',code:'Invite a friend',join:'Enter a code',request:'Friend request',sent:'Request sent',remove:'Stop sharing?'}[view];
    let body='';
    if(view==='friends'){
      const members=people().map(key=>`<div class="cp-member">
        <div class="cp-member-name"><span class="${kind(key)}${prefs[key]?.visible===false?' cp-off':''}" data-name="${key}" ${key==='you'?'':'data-cp="toggle" role="button" tabindex="0" aria-pressed="'+prefs[key].visible+'"'} ${prefs[key]?tone(key):''}>${dot(key)}<span class="cp-name">${label(key)}</span></span>
        ${key==='you'?'':`<button class="cp-unlink" data-cp="remove" data-id="${key}" aria-label="Stop sharing with ${label(key)}">${icons.X}</button>`}</div></div>`).join('');
      const open=pending.map(p=>action(p.type,({sent:'Waiting for approval',code:'Your invite code',request:'Review request'})[p.type],'UserRoundCheck',p.id)).join('');
      body=`<div class="cp-members">${members}</div>${open}<div class="cp-footer">${action('invite','Invite','UserRoundPlus')}${action('join','Enter code','Ticket')}</div>`;
    }else if(view==='join'){
      body=`<form class="cp-join"><label class="cp-field">Friend code<input type="text" name="code" maxlength="24" autocomplete="off" spellcheck="false" required></label>
        <div class="cp-note">Share daily silver totals from today</div>
        <button class="cp-command" type="submit">Request access ${icons.ArrowRight}</button></form>`;
    }else if(view==='remove'){
      body=`<div class="cp-note">${label(id)}</div><div class="cp-footer">${action('friends','Cancel')}${action('revoke','Stop sharing',null,id)}</div>`;
    }else {
      const match=pending.find(p=>p.id===id);
      if(!match)return show();
      const until=new Date(match.expires).toLocaleTimeString([],{hour:'2-digit',minute:'2-digit'});
      if(view==='code'){
        body=`<div class="cp-code">${code?.match(/.{4}/g)?.join('-') || 'Create a new invite'}</div><div class="cp-note">${icons.Clock3} Expires at ${until}</div>
        <div class="cp-footer">${code?action('copy','Copy code'):''}${action('revoke','Cancel invite',null,id)}</div>`;
      }else{
        const approval=view==='request';
        body=`<div class="cp-note">Match this number with your friend</div><div class="cp-code">${id.slice(-6).toUpperCase()}</div>
          <div class="cp-note">${approval?'Share daily silver totals from today':'Waiting for approval'} · ${until}</div>
          <div class="cp-footer">${approval?action('accept','Accept','Check',id):''}${action('revoke',approval?'Decline':'Cancel request',null,id)}</div>`;
      }
    }
    panel.hidden=false;
    panel.dataset.mode=mode;
    panel.setAttribute('aria-label',title);
    panel.innerHTML=`<div class="cp-pophead">${view==='friends'?icons.UsersRound:`<button data-cp="friends" class="cp-icon" aria-label="Back">${icons.ChevronLeft}</button>`}<h2>${title}</h2><button class="cp-icon" data-cp="close" aria-label="Close">${icons.X}</button></div>${body}<div role="status" class="cp-note" ${issue?'':'hidden'}>${messages[issue]||''}</div>`;
    manage.setAttribute('aria-expanded','true');
    positionPanel();
    if(view==='join')panel.querySelector('input').focus();
  }
  function openColours(id,source) {
    if(!prefs[id])return;
    close();
    anchor=source.isConnected?source:els.calendarTotals.querySelector(`[data-pick="${id}"]`);
    mode='palette';selection=id;
    panel.dataset.mode=mode;
    panel.setAttribute('aria-label','Change colour');
    panel.innerHTML=`<div class="cp-colours">${colours.map((colour,j)=>`<button class="cp-swatch" type="button" data-cp="colour" data-id="${id}" data-col="${j}" style="--swatch:${colour}" aria-label="${swatches[j]}" aria-pressed="${j===prefs[id].colour}"><span>${j===prefs[id].colour?icons.Check:''}</span></button>`).join('')}</div>`;
    panel.hidden=false;
    anchor?.setAttribute('aria-expanded','true');
    positionPanel();
    panel.querySelector('[aria-pressed=true]')?.focus({preventScroll:true});
  }
  function finish(commit,returnFocus=false) {
    if(!editing)return;
    const {id,input,container,original,shell,slot}=editing;
    editing=null;
    const next=input.value.trim();
    slot.replaceWith(original);
    if(shell!==container)shell.replaceWith(container);
    if(commit && next && prefs[id] && next!==prefs[id].name) {
      prefs[id].name=next.slice(0,24);
      save();
      renderSalesCalendar();
      if(mode==='friends')show();
    }
    if(returnFocus)els.calendarTotals.querySelector(`[data-name="${id}"]`)?.focus({preventScroll:true});
  }
  function context(e) {
    if(e.target.closest('.cp-edit'))return;
    const pick=e.target.closest('[data-pick],[data-name] .cp-dot');
    if(pick){
      e.preventDefault();e.stopPropagation();
      const id=pick.dataset.pick||pick.closest('[data-name]').dataset.name;
      finish(true);
      openColours(id,pick);
      return;
    }
    const container=e.target.closest('[data-name]');
    const id=container?.dataset.name;
    if(!id||id==='you'||!prefs[id]||(!container.matches('.cp-chip')&&!e.target.closest('.cp-name')))return;
    e.preventDefault();e.stopPropagation();
    finish(true);
    if(!panel.contains(container))close();
    let shell=container;
    if(container.matches('button')){
      shell=document.createElement('span');
      shell.className=container.className+' cp-editing';
      shell.innerHTML=container.innerHTML;
      container.replaceWith(shell);
    }
    const original=shell.querySelector('.cp-name');
    const slot=document.createElement('span');
    slot.className='cp-edit '+kind(id);
    const ghost=document.createElement('span');
    ghost.setAttribute('aria-hidden','true');
    const input=document.createElement('input');
    input.type='text';input.maxLength=24;input.autocomplete='off';input.spellcheck=false;
    input.setAttribute('aria-label','Friend nickname');
    input.value=prefs[id].name;
    const resize=()=>{ghost.textContent=input.value||' '};
    resize();slot.append(ghost,input);
    original.replaceWith(slot);
    editing={id,input,container,shell,original,slot};
    input.addEventListener('input',resize);
    input.addEventListener('blur',()=>{if(editing?.input===input)finish(true)});
    input.addEventListener('keydown',evt=>{
      if(!evt.isComposing && (evt.key==='Enter'||evt.key==='Escape')){
        evt.preventDefault();evt.stopPropagation();finish(evt.key==='Enter',true);
      }
    });
    input.focus({preventScroll:true});input.select();
  }
  page.addEventListener('contextmenu',context,true);
  page.addEventListener('keydown',e=>{
    if(e.target.matches('[role=button][data-cp=toggle]') && (e.key==='Enter'||e.key===' ')) {
      e.preventDefault(); e.target.click(); return;
    }
    if(e.key==='ContextMenu'||(e.key==='F10'&&e.shiftKey)||
      (e.target.matches('[data-pick]')&&(e.key==='Enter'||e.key===' ')))context(e);
  });
  manage.addEventListener('click',()=>{
    if(mode==='friends')close();
    else {show();refresh();}
  });
  panel.addEventListener('submit',e=>{
    e.preventDefault();
    const input=panel.querySelector('[name=code]');
    const entered=input.value.toUpperCase().replace(/[\s-]/g,'');
    command('join',{code:entered});
  });
  page.addEventListener('click',async event=>{
    if(event.target.closest('.cp-edit'))return;
    if(event.pointerType==='touch'&&event.target.closest('[data-pick]'))return context(event);
    const button=event.target.closest('[data-cp]');
    if(!button)return;
    event.stopPropagation();
    const op=button.dataset.cp,id=button.dataset.id||button.dataset.name;
    if(op==='close'){close();manage.focus({preventScroll:true});return;}
    if(op==='toggle'){
      const inMenu=panel.contains(button);
      prefs[id].visible=!prefs[id].visible;
      close();save();renderSalesCalendar();
      if(inMenu){show();return;}
      els.calendarTotals.querySelector(`[data-name="${id}"]`)?.focus({preventScroll:true});return;
    }
    if(op==='colour'){
      const colour=Number(button.dataset.col);
      const other=people().find(k=>prefs[k].colour===colour);
      if(other)prefs[other].colour=prefs[id].colour;
      prefs[id].colour=colour;
      close();save();renderSalesCalendar();
      els.calendarTotals.querySelector(`[data-pick="${id}"]`)?.focus({preventScroll:true});return;
    }
    if(op==='copy'){
      try{await navigator.clipboard.writeText(code.match(/.{4}/g).join('-'));button.textContent='Copied';}
      catch{window.getSelection().selectAllChildren(panel.querySelector('.cp-code'));}
      return;
    }
    if(op==='invite'||op==='join'){
      const open=pending.find(p=>op==='invite'?p.type!=='sent':p.type==='sent');
      if(open)return show(open.type,open.id);
      if(op==='invite')return command('invite');
    }
    if(op==='accept'||op==='revoke')return command(op==='accept'?'accept':'remove',{id});
    show(op,id);
  },true);
  document.addEventListener('keydown',e=>{
    if(e.key==='Escape'&&mode){
      const target=anchor||manage;
      close();target.focus({preventScroll:true});
    }
  });
  document.addEventListener('pointerdown',e=>{
    if(mode && !panel.contains(e.target) && !top.contains(e.target))close();
  });
  new ResizeObserver(place).observe(heading);
  new MutationObserver(place).observe(page,{attributes:true,attributeFilter:['class']});
  window.addEventListener('online',()=>{if(active||issue)refresh();});
  window.addEventListener('offline',()=>{if(active)update({error:'offline'});});
  return {draw,sessionsLoaded};
})();
