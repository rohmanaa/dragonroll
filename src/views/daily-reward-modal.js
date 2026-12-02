/* daily-reward-modal.js — Hadiah Harian 30 hari sebagai MODAL di Lobby (dulu tab "Hadiah" di halaman Misi & Hadiah).
   Skrip klasik: UT.DailyRewardModal.mount(env, {toast, buzz, sound, onChange}) -> {open, close, apply, isOpen, needsAttention}.
   Semua status & klaim = SERVER (daily_reward_get / claim_daily_reward lewat UT.WalletService); nominal ditentukan server.
   Modal muncul otomatis SEKALI per hari (WIB) saat Lobby dibuka dan hadiah hari itu belum diklaim. Dipasang di pages/lobby.html (#dailyMd). */
(function (root) {
  'use strict';
  var UT = root.UT = root.UT || {};
  var D = root.document;
  var IC = 'assets/images/ui/';
  /* Label hadiah login 30 hari. Nominal SEBENARNYA diputuskan server (_daily_reward_for di supabase/migrations/202611390001_daily_reward_30.sql);
     tests/daily-reward-30.test.js menjaga keduanya tetap sama. Bolos 1 hari (WIB) = ulang dari Hari 1 (streak ketat, dihitung server). */
  const DAYS=30,C1='item-icons/koin-tumpuk',C2='gem-medal-icons/kantong-koin',GM='gem-medal-icons/berlian-biru',BX='chest-packs/peti-kayu';
  const R=[
   {t:'300 Coin',ic:C1},{t:'500 Coin',ic:C2},{t:'Mystery Box ×1',ic:BX},{t:'5 Gem',ic:GM},{t:'800 Coin',ic:C1},{t:'10 Gem',ic:GM},{t:'2.000 Coin + 15 Gem',ic:C2},
   {t:'400 Coin',ic:C1},{t:'600 Coin',ic:C2},{t:'8 Gem',ic:GM},{t:'1.000 Coin',ic:C1},{t:'Mystery Box ×1',ic:BX},{t:'12 Gem',ic:GM},{t:'3.000 Coin + 20 Gem',ic:C2},
   {t:'500 Coin',ic:C1},{t:'700 Coin',ic:C2},{t:'10 Gem',ic:GM},{t:'1.200 Coin',ic:C1},{t:'Mystery Box ×1',ic:BX},{t:'15 Gem',ic:GM},{t:'4.000 Coin + 25 Gem',ic:C2},
   {t:'600 Coin',ic:C1},{t:'800 Coin',ic:C2},{t:'12 Gem',ic:GM},{t:'Frame Misteri',ic:'item-icons/frame-misteri',fm:1},{t:'Mystery Box ×1',ic:BX},{t:'18 Gem',ic:GM},{t:'3.000 Coin + 20 Gem',ic:C2},
   {t:'2.000 Coin',ic:C1},{t:'6.000 Coin + 50 Gem',ic:'chest-packs/peti-emas'}];
  const WM={'jaringan':'Tidak dapat terhubung ke server.','belum-login':'Silakan login ulang.','sedang-diproses':'Sedang diproses...','sudah-klaim':'Sudah diklaim.','mode-lokal':'Masuk ke akun untuk mengklaim.'};
  const SEEN_KEY='ut:daily-modal-day';
  const wibDay=()=>new Date(Date.now()+7*3600*1000).toISOString().slice(0,10);   /* hari reset = WIB */
  const fmtReset=at=>{const s=Math.max(0,Math.ceil((at-Date.now())/1000));return [s/3600|0,(s%3600)/60|0,s%60].map(v=>String(v).padStart(2,'0')).join(':')};

  function mount(env, o) {
    o = o || {};
    const $ = s => D.querySelector(s);
    const md = $('#dailyMd');
    if (!md) return null;
    const PD = root.PlayerData, WS = () => root.UT && UT.WalletService && UT.WalletService.get();
    const SV = () => !!(PD && PD.serverMode && PD.serverMode());
    let SD = null, DRESET = 0, busy = false, open = false;

    function applyDaily(r){if(!r||!r.ok)return false;SD={claimed:+r.claimed||0,today:!!r.claimed_today,box:+r.box||0};DRESET=Date.now()+(+r.seconds_to_reset||0)*1000;return true}
    const dState=i=>!SD?'wait':i<SD.claimed?'done':(i===SD.claimed&&!SD.today&&SD.claimed<DAYS)?'now':'wait';
    const dayNow=()=>!!SD&&!SD.today&&SD.claimed<DAYS;

    let tt; function toast(m){const t=$('#dm-toast');if(!t||env.disposed)return;t.textContent=m;t.classList.add('on');clearTimeout(tt);tt=setTimeout(()=>t.classList.remove('on'),2600)}
    function burst(el,kind){
      try{const PF=UT.ParticleFX;if(!el||!PF||typeof PF.burstFromElement!=='function')return;
       const st={coin:{colors:['#ffd24a','#fff3ad','#e99b26'],shape:'bar'},gem:{colors:['#55ddff','#b8f5ff','#7a9dff'],shape:'square'},mixed:{colors:['#ffd24a','#55ddff','#fff3ad','#b8f5ff'],shape:'square'},chest:{colors:['#ffd24a','#fff3ad','#d99c4a'],shape:'square'}}[kind]||{colors:['#ffd24a','#fff3ad'],shape:'square'};
       PF.burstFromElement(el,{count:14,tier:'L2',colors:st.colors,shape:st.shape,distance:56,size:7,duration:620,seed:(Date.now()&0xffff)>>>0,fid:'daily-claim'})}catch(e){}}

    function html(){
      let h='';
      if(!SV())return '<div class="dmsg">Masuk ke akun untuk<br>mengklaim hadiah harian.</div>';
      if(!SD)return '<div class="dmsg">Memuat hadiah…</div>';
      h+='<div class="dlist" id="dlist"><div class="dgrid">';
      R.forEach((d,i)=>{const n=i+1,st=dState(i),ms=n%7===0,grand=n===DAYS;
        const vr=st==='now'?' hp':(ms||grand)?' gold':'';
        h+='<div class="dc ut-sc'+vr+(st==='done'?' off':'')+' '+st+(ms?' ms':'')+(d.fm?' fm':'')+(grand?' grand':'')+'" data-i="'+i+'"><span class="ut-sc-l">Hari '+n+'</span><span class="ut-sc-ico"><img class="di" src="'+IC+d.ic+'.webp" alt=""></span><span class="ut-sc-v dt">'+d.t+'</span>'+(st==='done'?'<img class="ck" src="'+IC+'white-glyphs/centang.webp" alt="">':'')+'</div>'});
      h+='</div></div><div class="dfoot"><div class="dnote">Login tiap hari tanpa bolos · Reset 00.00 WIB : <b id="dm-rs">'+fmtReset(DRESET)+'</b></div>'+
        (dayNow()?'<button class="dclaim ut-gl ut-c-y" type="button" data-day="1"><span>KLAIM</span></button>':'')+'</div>';
      return h}
    function paint(keepScroll){
      const b=$('#dm-body');if(!b)return;const old=keepScroll&&$('#dlist')?$('#dlist').scrollTop:null;
      b.innerHTML=html();
      const L=$('#dlist');if(!L)return;
      if(old!=null){L.scrollTop=old;return}
      const t=L.querySelector('.dc.now')||L.querySelector('.dc.wait');   /* gulir ke hari yang sedang berjalan */
      if(t)L.scrollTop=Math.max(0,t.offsetTop-L.clientHeight/2+t.offsetHeight/2)}

    async function reload(){const w=WS();if(!w||!w.dailyGet)return;const d=await w.dailyGet();if(env.disposed)return;if(applyDaily(d)){if(open)paint(true);if(o.onChange)o.onChange(dayNow())}}
    async function claim(btn){
      if(busy)return;if(!SV()){toast(WM['mode-lokal']);return}
      busy=true;
      try{const w=WS(),r=w?await w.claimDaily():{ok:false,reason:'jaringan'};
        if(env.disposed)return;
        if(!r.ok){toast(WM[r.reason]||'Klaim gagal.');await reload();return}
        const row=R[(r.day||1)-1]||R[0];let msg=row.t;
        if(r.type==='box')msg='Mystery Box ×1 (buka lewat Inventory)';
        else if(r.type==='powerup')msg=row.t+' (Power)';
        const fi=r.item&&UT.ItemCatalog&&UT.ItemCatalog.byId?UT.ItemCatalog.byId(r.item):null;
        if(r.item)msg+=' + '+(fi?fi.name:'Frame eksklusif')+' masuk ke Frame-mu!';   /* Hari 30: terungkap setelah diklaim */
        applyDaily({ok:true,claimed:r.day,claimed_today:true,box:(SD?SD.box:0)+(r.box?1:0),seconds_to_reset:r.seconds_to_reset});
        if(o.sound)o.sound('claim');if(o.buzz)o.buzz();
        paint(true);toast('Hadiah Diklaim! '+msg);
        burst($('#dbox'),r.type==='box'?'chest':r.gems>0?(r.coins>0?'mixed':'gem'):'coin');
        if(o.onChange)o.onChange(false);if(o.onClaimed)o.onClaimed()}
      finally{busy=false}}

    function openModal(){
      if(open||env.disposed)return;open=true;md.hidden=false;paint(false);reload();
      try{D.sessionStorage.setItem(SEEN_KEY,wibDay())}catch(e){}
      const c=$('.dclaim');if(c)try{c.focus({preventScroll:true})}catch(e){}}
    function closeModal(){if(!open)return;open=false;md.hidden=true}

    env.on(md,'click',e=>{
      if(e.target===md||e.target.closest('#dm-x')){if(o.buzz)o.buzz();closeModal();return}
      const dc=e.target.closest('.dc');
      if(dc&&!e.target.closest('button')){const st=dState(+dc.dataset.i);
        if(st==='now'){claim(dc);}else if(SD)toast(st==='done'?'Hadiah sudah diklaim.':+dc.dataset.i>SD.claimed?'Belum waktunya, login besok!':'Sudah klaim hari ini, kembali besok!');return}
      const b=e.target.closest('button[data-day]');if(b&&!b.disabled){if(o.buzz)o.buzz();claim(b)}});
    env.on(D,'keydown',e=>{if(e.key==='Escape'&&open)closeModal()});
    env.setInterval(()=>{if(!open||D.hidden||!SD)return;const r=$('#dm-rs');if(r)r.textContent=fmtReset(DRESET)},1000);
    env.own(()=>{open=false;if(md)md.hidden=true});

    return {
      isOpen:()=>open, open:openModal, close:closeModal, dayNow,
      /* dipanggil Lobby tiap data harian dari server tiba; true = modal dibuka otomatis (sekali per hari WIB) */
      apply(d){
        if(!applyDaily(d))return false;
        if(open)paint(true);
        let seen='';try{seen=D.sessionStorage.getItem(SEEN_KEY)||''}catch(e){}
        if(dayNow()&&seen!==wibDay()&&!D.hidden&&!open&&SV()){openModal();return true}
        return false}
    };
  }
  UT.DailyRewardModal = { mount: mount, R: R };
})(window);
