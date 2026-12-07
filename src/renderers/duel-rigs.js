/* Ular Tangga Blok — src/renderers/duel-rigs.js
   RIG KARAKTER DUEL (UT.DuelRigs): Shuri (pemanah, key 'shuri'), Raja Blok (ksatria bermahkota, key 'rajablok') dan Pillager (NPC Computer, key 'pillager').
   Karakter voxel PROSEDURAL (bukan palet CharacterData) dengan ±30 sendi: pinggul, torso, kepala 3 sumbu, bahu+siku kiri/kanan,
   pinggul+lutut kiri/kanan, jubah/ekor rambut. Satu sumber untuk:
     - duel PVP (src/gameplay/js/duel-ui.js) -> UT.DuelRigs.toolkit(THREE) = {buildArcher, buildKnight, applyPose, Z, ...}
     - halaman lain yang meminta rig lewat UT.CharacterRigAdapter.resolve/create('shuri'|'rajablok') (didaftarkan di sini, bersama 6 rig palet).
   API:
     UT.DuelRigs.keys                       -> ['shuri','rajablok'] (skin katalog); UT.DuelRigs.npc -> ['pillager']
     UT.DuelRigs.resolve(key)               -> {ok, baseModelKey, type:'duel-rig'} tanpa membuat mesh
     UT.DuelRigs.create(THREE, key, opts)   -> {ok, root, setPose(patch), dispose(), rig} (pose awal netral; setPose menimpa sendi, mis. {hy:.3})
     UT.DuelRigs.toolkit(THREE)             -> pembangun mentah untuk duel
   Butuh DOM (canvas 16x16 untuk wajah). Skrip klasik, tanpa import/export. Letakkan SETELAH character-data.js agar terdaftar di adapter. */
(function (root) {
  'use strict';
  var UT = root.UT = root.UT || {};
  if (UT.DuelRigs && UT.DuelRigs.toolkit) return;

  var KINDS = { shuri: 'archer', rajablok: 'knight', pillager: 'archer' };
  var SKIN_KEYS = ['shuri', 'rajablok'];   /* karakter katalog (skin); 'pillager' = NPC Computer, bukan item katalog */
  var INFO = { shuri: { name: 'Shuri', role: 'Pemanah' }, rajablok: { name: 'Raja Blok', role: 'Ksatria Mahkota Merah' }, pillager: { name: 'Pillager', role: 'Penjarah berpanah-lintang (NPC Computer)' } };

  function toolkit(THREE) {
    const cl = (v, a = 0, b = 1) => Math.max(a, Math.min(b, v));

    /* ===== Karakter: Pemanah voxel (Shuri) + rig ===== */
    const S=1/16, V3=THREE.Vector3;
    const flashMats=[];
    const mat=(c,e)=>{const m=new THREE.MeshLambertMaterial({color:c});if(e){m.emissive=new THREE.Color(e)}else flashMats.push(m);return m};
    const bx=(p,w,h,d,m,x=0,y=0,z=0)=>{const o=new THREE.Mesh(new THREE.BoxGeometry(w*S,h*S,d*S),m);o.position.set(x*S,y*S,z*S);o.castShadow=true;p.add(o);return o};
    const gp=(p,x=0,y=0,z=0)=>{const g=new THREE.Group();g.position.set(x*S,y*S,z*S);g.rotation.order='YXZ';p.add(g);return g};

    function faceTex(kind){
      const c=document.createElement('canvas');c.width=c.height=16;const x=c.getContext('2d');
      x.fillStyle='#f2b896';x.fillRect(0,0,16,16);
      const px=(col,a,b,w,h)=>{x.fillStyle=col;x.fillRect(a,b,w,h)};
      px('#e2a07c',0,15,16,1);
      const brow='#a8801e',ink='#3a2418';
      if(kind===2){ // kena hit: mata terpejam, alis naik, mulut terbuka
        px(brow,3,4,4,1);px(brow,9,4,4,1);px(ink,3,8,4,1);px(ink,9,8,4,1);px(ink,4,9,2,1);px(ink,10,9,2,1);
        px('#7a2a2a',6,11,4,3);px('#3a1010',7,12,2,1);
      }else{
        if(kind===1){px(brow,3,5,3,1);px(brow,5,6,2,1);px(brow,10,5,3,1);px(brow,9,6,2,1)}
        else{px(brow,3,5,4,2);px(brow,9,5,4,2)}
        px(ink,3,7,4,1);px(ink,9,7,4,1);                 // kelopak berat (mata sipit)
        px('#ffffff',3,8,4,1);px('#ffffff',9,8,4,1);
        px('#2f7a4e',4,8,2,1);px('#2f7a4e',10,8,2,1);px('#0c2a18',5,8,1,1);px('#0c2a18',11,8,1,1);
        px('#d98f6e',3,9,4,1);px('#d98f6e',9,9,4,1);     // kantung mata
        if(kind===3){px('#7a2a2a',5,12,6,1);px('#ffffff',6,12,4,1);px('#7a2a2a',4,11,1,1);px('#7a2a2a',11,11,1,1)}
        else if(kind===1){px('#8a4538',6,12,4,1);px('#8a4538',5,13,1,1);px('#8a4538',10,13,1,1)}
        else{px('#a85a48',6,12,4,1)}
      }
      const t=new THREE.CanvasTexture(c);t.magFilter=t.minFilter=THREE.NearestFilter;return t;
    }

    /* Wajah Pillager: kulit abu-kehijauan, alis menyatu, hidung besar, mulut cemberut */
    function pillagerFace(kind){
      const c=document.createElement('canvas');c.width=c.height=16;const x=c.getContext('2d');
      x.fillStyle='#8e9b94';x.fillRect(0,0,16,16);
      const px=(col,a,b,w,h)=>{x.fillStyle=col;x.fillRect(a,b,w,h)};
      px('#7f8c85',0,15,16,1);
      const brow='#1d1d21',ink='#16161a';
      if(kind===2){ // kena hit: mata menyipit, mulut terbuka
        px(brow,2,4,5,1);px(brow,9,4,5,1);px(ink,3,8,3,1);px(ink,10,8,3,1);px('#4a2a2a',5,12,6,3);px('#241010',6,13,4,1);
      }else{
        px(brow,2,5,12,2);
        if(kind===1){px(brow,3,4,3,1);px(brow,10,4,3,1)}
        px('#e6ebe8',3,8,3,1);px('#e6ebe8',10,8,3,1);px('#2a3b52',4,8,2,1);px('#2a3b52',10,8,2,1);px(ink,5,8,1,1);px(ink,11,8,1,1);
        px('#6e7b74',3,9,4,1);px('#6e7b74',9,9,4,1);
        px('#6e7b74',6,8,4,5);px('#5e6a64',7,11,2,2);
        if(kind===3){px('#3a2020',4,13,8,2);px('#e6e6e6',5,13,6,1)}
        else{px('#3a2a28',4,14,8,1);px('#5a3a34',5,13,6,1)}
      }
      const t=new THREE.CanvasTexture(c);t.magFilter=t.minFilter=THREE.NearestFilter;return t;
    }

    /* variant 'pillager' = penjarah berpanah-lintang (NPC Computer); tanpa variant = Shuri (pemanah) */
    function buildArcher(variant){
      const P=variant==='pillager';
      const M={skin:mat(0xf2b896),hair:mat(0xf6d93a),hairL:mat(0xfff08a),hairD:mat(0xd9a820),
        tun:mat(0x5a6b45),tunD:mat(0x3a4a2c),leath:mat(0x6a4326),leathD:mat(0x4a2f1b),boot:mat(0x4e3a4a),pant:mat(0x3b3342),
        cape:mat(0xc43e14),capeIn:mat(0x8a2a10),scarf:mat(0xd6501e),scarfD:mat(0xa8380f),brac:mat(0x5a4458),
        pink:mat(0xe0508a),wood:mat(0xe8832a),steel:mat(0xf3efc8),feather:mat(0xf4b6d0),
        gold:mat(0xf0c040,0x4a3200),bow:mat(0x5cf06a,0x1d7a2a),leaf:mat(0xb8ffb0,0x2a8a3a),str:mat(0xf4f4e6,0x555544)};
      if(P)Object.assign(M,{skin:mat(0x8e9b94),noseM:mat(0x6e7b74),brow:mat(0x1d1d21),tun:mat(0x40444d),tunD:mat(0x2b2e35),leath:mat(0x5c4430),leathD:mat(0x3b2d20),
        boot:mat(0x2d2722),pant:mat(0x373a42),scarf:mat(0x2b2e35),scarfD:mat(0x1d2025),brac:mat(0x4a4e57),pink:mat(0x9aa0a8),feather:mat(0xcfd3d8),
        wood:mat(0x6e4d2b),steel:mat(0xc9ced6),gold:mat(0x8c919b),str:mat(0xd8d2c0,0x333322)});
      const FT=P?pillagerFace:faceTex;
      const faceM=new THREE.MeshLambertMaterial({map:FT(0)});flashMats.push(faceM);
      const A={mats:M,faceM,tex:[0,1,2,3].map(FT),hairOff:P?[]:[{x:0,y:0},{x:0,y:0},{x:0,y:0}],cloakOff:{x:0}};
      const root=new THREE.Group();A.root=root;
      const flip=gp(root,0,16,0);A.flip=flip;
      const body=gp(flip,0,-16,0);A.body=body;
      const hips=gp(body,0,12,0);A.hips=hips;
      // kaki
      const leg=(sx)=>{const h=gp(hips,sx*2.1,0,0);bx(h,4.2,6,4.2,M.pant,0,-3,0);bx(h,4.6,2,4.6,M.tunD,0,-.3,0);
        const k=gp(h,0,-6,0);bx(k,4.2,6,4.2,M.pant,0,-3,0);bx(k,4.8,3.4,5.2,M.boot,0,-4.3,.4);bx(k,4.9,1,5.4,M.leathD,0,-2.4,.4);return[h,k]};
      [A.hipL,A.knL]=leg(1);[A.hipR,A.knR]=leg(-1);
      // torso: zirah zaitun
      const torso=gp(hips,0,0,0);A.torso=torso;
      bx(torso,8.4,12,4.2,M.tunD,0,6,0);bx(torso,8.8,6.4,4.7,M.tun,0,8.8,0);
      for(const s of[-1,1]){bx(torso,.7,5.6,.3,M.tunD,s*2,8.8,2.45);}
      bx(torso,5.4,.7,.3,M.tunD,0,9.6,2.45);bx(torso,5.4,.7,.3,M.tunD,0,7.6,2.45);
      bx(torso,8.8,1.8,4.8,M.leath,0,1.7,0);bx(torso,2,1.8,.6,M.gold,0,1.7,2.55);
      bx(torso,6.2,4.5,.7,M.tun,0,-1.2,2.5);bx(torso,6.2,4.5,.7,M.tun,0,-1.2,-2.5);
      const strap=bx(torso,1.2,13,.5,M.leath,0,6.5,2.65);strap.rotation.z=.55;
      // syal/kerah oranye tinggi
      bx(torso,10.6,3.2,6.6,M.scarf,0,12.4,0);bx(torso,11,1,6.9,M.scarfD,0,10.9,0);
      bx(torso,5,5,1.4,M.scarf,2,9.5,2.9);bx(torso,5,2,1.5,M.scarfD,2,6.6,2.95);
      // jubah merah-oranye (2 segmen)
      const cl=gp(torso,0,11.8,-2.8);A.cloak=cl;if(!P){bx(cl,10,14,.9,M.cape,0,-7,-.4);bx(cl,10.2,2,1.1,M.capeIn,0,-.5,-.2)}
      const cl2=gp(cl,0,-14,0);A.cloak2=cl2;if(!P){bx(cl2,11,7,.9,M.cape,0,-3.5,-.4);bx(cl2,3.4,3.4,.95,M.capeIn,-3.5,-6.5,-.5);bx(cl2,3.4,2.4,.95,M.capeIn,3.5,-5.5,-.5);bx(cl2,3,2,.95,M.cape,0,-7.5,-.45)}
      // tabung panah (sirip pink menyembul)
      if(!P){const q=gp(torso,-2.4,10.5,-4.8);q.rotation.z=.5;bx(q,3.8,9,3.4,M.leathD,0,0,0);bx(q,4.1,1,3.7,M.gold,0,3.5,0);
      for(let i=0;i<4;i++){bx(q,.6,4,.6,M.wood,-1.3+i*.9,6,(i%2)*.8-.4);bx(q,.5,2,1.8,i%2?M.feather:M.pink,-1.3+i*.9,8.2,(i%2)*.8-.4)}}
      // kepala
      const head=gp(torso,0,12,0);A.head=head;
      const sk=M.skin;
      const hm=new THREE.Mesh(new THREE.BoxGeometry(8*S,8*S,8*S),[sk,sk,sk,sk,faceM,sk]);hm.position.y=4*S;hm.castShadow=true;head.add(hm);
      if(P){bx(head,2.6,4.8,2.6,M.noseM,0,2.8,5.2);bx(head,3.4,1.2,1.5,M.noseM,0,.9,5.3);bx(head,8.6,1.1,.9,M.brow,0,5.7,4.3)}     // hidung besar + alis menyatu
      else{bx(head,1.9,2.2,1.5,M.skin,0,3.3,4.7);bx(head,1.9,.8,.5,M.skin,0,2.4,5.2);          // hidung
      for(const s of[1,-1])bx(head,1,2.6,1.8,M.skin,s*4.5,3.4,-.3)}                       // telinga manusia
      A.tufts=[];
      if(!P){
      // rambut: poni miring + sapuan panjang ke belakang
      bx(head,9,2,9.2,M.hair,0,8.6,-.2);bx(head,7.6,1.4,8,M.hairL,0,9.9,-.9);bx(head,5,1,5,M.hairL,0,10.8,-1.4);
      bx(head,9,1.5,1.7,M.hair,0,7.6,4.4);bx(head,3.6,2.2,1.7,M.hair,2.6,6.5,4.5);bx(head,2,3,1.7,M.hairD,3.5,5,4.5);
      for(const s of[1,-1]){bx(head,1.8,5,5.8,M.hair,s*4.7,6.2,-1.4);bx(head,1.2,2.6,1.4,M.hairD,s*4.5,5.0,2.6)}
      bx(head,8.8,6,1.6,M.hair,0,5.5,-4.4);
      for(let i=0;i<3;i++){
        const g1=gp(head,(i-1)*.8,8.2-i*2.3,-4.4);bx(g1,8.2-i*1.2,2.4,6,i===0?M.hairL:M.hair,0,0,-3);
        const g2=gp(g1,0,0,-6);bx(g2,6.8-i*1.1,2,5,i%2?M.hairD:M.hair,0,-.2,-2.5);
        const g3=gp(g2,0,0,-5);bx(g3,4.4-i*.7,1.6,3.8,M.hair,0,-.4,-1.9);bx(g3,2,1.2,2,M.hairD,0,-.6,-4.2);
        A.tufts.push({g1,g2,g3});
      }
      }
      // lengan: kulit terbuka + bracer ungu + pauldron zaitun
      const arm=(sx)=>{const sh=gp(torso,sx*6.2,10.5,0);bx(sh,5.4,2.6,5.4,M.tunD,0,.5,0);for(let i=0;i<3;i++)bx(sh,1.7,.9,5.4,M.tun,-1.8+i*1.8,-1.2,0);
        bx(sh,4.2,6,4.2,P?M.tun:M.skin,0,-3,0);
        const el=gp(sh,0,-5.5,0);bx(el,3.8,6,3.8,P?M.tun:M.skin,0,-3,0);bx(el,4.6,4.6,4.6,M.brac,0,-3.6,0);bx(el,4.8,.8,4.8,M.leathD,0,-1.1,0);
        const hd=gp(el,0,-6,0);bx(hd,3.7,3,3.7,M.skin,0,-.6,0);bx(hd,3.9,.8,3.9,M.leathD,0,.6,0);return[sh,el,hd]};
      [A.shL,A.elL,A.handL]=arm(1);[A.shR,A.elR,A.handR]=arm(-1);
      // busur sulur hijau
      const bw=gp(A.handL,0,-1.2,0);A.bow=bw;
      if(P){ // panah-lintang: popor kayu, rel besi, busur melintang (sumbu x), tali ditarik di bidang x-z
        bx(bw,2.2,2.6,18,M.wood,0,-.2,4.5);bx(bw,2.6,3.2,2.4,M.leathD,0,-2.8,-1);bx(bw,2.4,.8,12,M.steel,0,1.3,6.5);
        bx(bw,31,1.8,1.8,M.leath,0,0,-4.5);
        for(const g of[1,-1]){bx(bw,1.6,2.2,2.2,M.steel,g*15.6,0,-4.5);bx(bw,1.4,2.4,2.4,M.gold,g*2.4,0,-4.5)}
      }else{
      bx(bw,2,4,2,M.leathD,0,0,0);bx(bw,2.4,.9,2.4,M.gold,0,2.2,0);bx(bw,2.4,.9,2.4,M.gold,0,-2.2,0);
      for(const g of[1,-1])for(let k=1;k<=7;k++){const y=g*(2+k*1.8),z=-(k*k)*.085;const s=bx(bw,1.6,2.3,1.6,M.bow,0,y,z);s.rotation.x=Math.atan(-g*(2*k)*.085/1.8);
        const lf=bx(bw,3.4,.7,1,M.leaf,0,y,z);lf.rotation.z=(k%2?1:-1)*.5;lf.rotation.x=s.rotation.x}
      for(const g of[1,-1]){bx(bw,1.2,2.2,1.2,M.leaf,0,g*16.6,-4.6);bx(bw,3,.8,1,M.leaf,0,g*17.4,-4.8)}
      }
      const sg=()=>{const m=new THREE.Mesh(new THREE.BoxGeometry(.35*S,1,.35*S),M.str);bw.add(m);return m};
      A.s1=sg();A.s2=sg();
      const arr=gp(bw,0,0,-4.2);A.arrow=arr;
      bx(arr,.8,.8,17,M.wood,0,0,8.5);bx(arr,2.4,.8,2.8,M.steel,0,0,18.4);bx(arr,1.4,.8,1.4,M.steel,0,0,20.2);
      bx(arr,.3,2.8,3.6,M.pink,0,0,1.8);bx(arr,2.8,.3,3.6,M.feather,0,0,1.8);
      A.setNock=(zpx)=>{
        const seg=(m,ay,az,by,bz)=>{const dy=by-ay,dz=bz-az,L=Math.hypot(dy,dz);m.scale.y=L*S;m.position.set(0,(ay+by)/2*S,(az+bz)/2*S);m.rotation.x=Math.atan2(dz,dy)};
        seg(A.s1,16,-4.5,0,zpx);seg(A.s2,0,zpx,-16,-4.5);A.arrow.position.z=zpx*S;
      };
      if(P){A.arrow.position.y=1.9*S;
        A.setNock=(zpx)=>{const seg=(m,ax,az,bx2,bz)=>{const d=new THREE.Vector3(bx2-ax,0,bz-az),L=d.length();m.scale.y=L*S;m.position.set((ax+bx2)/2*S,.8*S,(az+bz)/2*S);m.quaternion.setFromUnitVectors(new THREE.Vector3(0,1,0),d.normalize())};
          seg(A.s1,16,-4.5,0,zpx);seg(A.s2,0,zpx,-16,-4.5);A.arrow.position.z=zpx*S}}
      A.setNock(-4.5);
      A.setFace=k=>{faceM.map=A.tex[k];faceM.needsUpdate=true};
      A.flash=f=>{for(const m of flashMats)m.emissive.setRGB(f,f*.15,f*.1)};
      root.traverse(o=>{if(o.isMesh)o.castShadow=true});
      return A;
    }

    /* ===== Sistem pose: semua sendi dilerp menuju target ===== */
    const Z=()=>({hipsRy:0,tx:0,ty:0,tz:0,hy:0,hx:0,hz:0,slx:0,sly:0,slz:0,elx:0,srx:0,sry:0,srz:0,erx:0,ery:0,hlx:0,klx:0,hrx:0,krx:0,tail:0,cloak:0,draw:0,bowT:0,rootY:0,rootRx:0,rootRy:0,rootRz:0,rootOff:0,pivot:16});
    function applyPose(A,J){
      const reachL=6*Math.cos(J.hlx)+6*Math.cos(J.hlx+J.klx),reachR=6*Math.cos(J.hrx)+6*Math.cos(J.hrx+J.krx);
      A.hips.position.y=(Math.max(reachL,reachR)+J.rootOff*16)*S;
      A.root.position.y=J.rootY;
      A.root.rotation.y=J.rootRy;
      A.flip.position.y=J.pivot*S;A.body.position.y=-J.pivot*S;
      A.flip.rotation.x=J.rootRx;A.flip.rotation.z=J.rootRz;
      A.hips.rotation.y=J.hipsRy;
      A.torso.rotation.set(J.tx,J.ty,J.tz);
      A.head.rotation.set(J.hx,J.hy,J.hz);
      A.shL.rotation.set(J.slx,J.sly,J.slz);A.elL.rotation.set(J.elx,0,0);
      A.shR.rotation.set(J.srx,J.sry,J.srz);A.elR.rotation.set(J.erx,J.ery,0);
      A.hipL.rotation.x=J.hlx;A.knL.rotation.x=J.klx;A.hipR.rotation.x=J.hrx;A.knR.rotation.x=J.krx;
      A.bow.rotation.x=-(J.slx+J.elx)+J.bowT;
      A.tufts.forEach((t,i)=>{const o=A.hairOff[i];
        t.g1.rotation.set(.42-i*.1+J.tail*.25+o.x,o.y+(i-1)*.08,0);
        t.g2.rotation.set(-.08+J.tail*.35+o.x*.9,o.y*.8,0);
        t.g3.rotation.set(-.22+J.tail*.45+o.x*.8,o.y*.6,0)});
      A.cloak.rotation.x=.08+J.cloak+A.cloakOff.x;A.cloak2.rotation.x=J.cloak*.7+A.cloakOff.x*.6;
    }

    /* ===== Raja Blok (ksatria bermahkota, mata merah, pedang menyala) ===== */
    function knightFace(kind){
      const c=document.createElement('canvas');c.width=c.height=16;const x=c.getContext('2d');
      x.fillStyle='#d8c6c0';x.fillRect(0,0,16,16);const px=(col,a,b,w,h)=>{x.fillStyle=col;x.fillRect(a,b,w,h)};
      px('#c0aaa6',0,15,16,1);
      if(kind===2){px('#2a1a1a',3,4,4,1);px('#2a1a1a',9,4,4,1);px('#ff3a2a',4,7,2,2);px('#ff3a2a',10,7,2,2);px('#3a1010',6,11,4,3);px('#7a1a1a',7,12,2,1)}
      else{px('#24262e',3,5,5,1);px('#24262e',8,5,5,1);px('#24262e',5,6,2,1);px('#24262e',9,6,2,1);
        px('#ffffff',3,7,4,2);px('#ffffff',9,7,4,2);px('#ff2a22',4,7,2,2);px('#ff2a22',10,7,2,2);px('#180000',5,8,1,1);px('#180000',11,8,1,1);
        if(kind===3){px('#5a1a1a',5,12,6,1);px('#ffffff',6,12,4,1)}else if(kind===1){px('#6a2a2a',5,12,6,1);px('#6a2a2a',4,13,1,1);px('#6a2a2a',11,13,1,1)}else px('#8a4a48',6,12,4,1)}
      const t=new THREE.CanvasTexture(c);t.magFilter=t.minFilter=THREE.NearestFilter;return t;
    }
    function buildKnight(){
      const M={skin:mat(0xd8c6c0),hair:mat(0x2a2a36),coat:mat(0x2a5bb0),coatD:mat(0x1c3f82),coatL:mat(0x4a7fd8),steel:mat(0xb8c0d0),steelD:mat(0x7a8296),leath:mat(0x4a3322),pant:mat(0x232a44),boot:mat(0x1c1c28),
        gold:mat(0xf0c040,0x5a3c00),gem:mat(0xff3a2a,0x8a0a00),blade:mat(0x9be8ff,0x2aa0d8),bladeC:mat(0xffffff,0x9fe8ff),cape:mat(0x9a1c1c),capeIn:mat(0x5a0e10)};
      const faceM=new THREE.MeshLambertMaterial({map:knightFace(0)});flashMats.push(faceM);
      const A={mats:M,faceM,tex:[0,1,2,3].map(knightFace),hairOff:[{x:0,y:0}],cloakOff:{x:0}};
      const root=new THREE.Group();A.root=root;
      const flip=gp(root,0,16,0);A.flip=flip;const body=gp(flip,0,-16,0);A.body=body;const hips=gp(body,0,12,0);A.hips=hips;
      const leg=(sx)=>{const h=gp(hips,sx*2.3,0,0);bx(h,4.6,6,4.6,M.pant,0,-3,0);bx(h,5,2.2,5,M.steelD,0,-.4,0);
        const k=gp(h,0,-6,0);bx(k,4.6,6,4.6,M.pant,0,-3,0);bx(k,5.2,3.6,5.8,M.boot,0,-4.3,.5);bx(k,5.4,1.2,5.4,M.steel,0,-2.2,0);return[h,k]};
      [A.hipL,A.knL]=leg(1);[A.hipR,A.knR]=leg(-1);
      const torso=gp(hips,0,0,0);A.torso=torso;
      bx(torso,9.2,12,4.8,M.coat,0,6,0);bx(torso,9.6,3,5.2,M.coatD,0,1.5,0);bx(torso,2.2,12,.5,M.gold,0,6,2.55);
      for(let i=0;i<3;i++)bx(torso,1.2,1.2,.5,M.gold,0,3+i*3.4,2.85);
      bx(torso,9.8,2,5.4,M.leath,0,1.2,0);bx(torso,2.4,2,.6,M.gold,0,1.2,2.85);
      bx(torso,5,6,.5,M.coatD,0,-2.2,2.6);bx(torso,5,6,.5,M.coatD,0,-2.2,-2.6);
      bx(torso,10,2.4,5.6,M.coatL,0,11.4,0);bx(torso,3.2,1.6,.6,M.gem,0,9.5,2.8);
      const cl1=gp(torso,0,11.5,-2.8);A.cloak=cl1;bx(cl1,10.4,14,.9,M.cape,0,-7,-.4);bx(cl1,10.6,1.8,1.1,M.gold,0,-.4,-.2);
      const cl2=gp(cl1,0,-14,0);A.cloak2=cl2;bx(cl2,11,6,.9,M.cape,0,-3,-.4);bx(cl2,3,2.6,1,M.capeIn,-3.6,-6.2,-.4);bx(cl2,3,2,1,M.capeIn,3.6,-5.8,-.4);
      const head=gp(torso,0,12,0);A.head=head;const sk=M.skin;
      const hm=new THREE.Mesh(new THREE.BoxGeometry(8*S,8*S,8*S),[sk,sk,sk,sk,faceM,sk]);hm.position.y=4*S;hm.castShadow=true;head.add(hm);
      bx(head,1.8,2,1.4,M.skin,0,3.3,4.6);for(const s of[1,-1])bx(head,1,2.4,1.6,M.skin,s*4.5,3.4,-.3);
      bx(head,8.8,1.8,9,M.hair,0,8.2,-.2);bx(head,8.8,5.5,1.6,M.hair,0,5.6,-4.4);bx(head,2,3,1.6,M.hair,-3.2,6.4,4.4);bx(head,2,2,1.6,M.hair,3.4,7,4.4);
      for(const s of[1,-1])bx(head,1.2,4,5,M.hair,s*4.5,6.3,-1.6);
      // mahkota emas bergerigi + permata merah
      bx(head,9.4,1.6,9.6,M.gold,0,9.9,-.2);
      for(const[x,z]of[[-3.6,-3.6],[0,-3.8],[3.6,-3.6],[-3.6,0],[3.6,0],[-3.6,3.6],[0,3.8],[3.6,3.6]])bx(head,1.8,2.6,1.8,M.gold,x,11.6,z);
      bx(head,1.6,1.6,.6,M.gem,0,9.9,4.7);bx(head,.6,1.6,1.6,M.gem,4.8,9.9,0);bx(head,.6,1.6,1.6,M.gem,-4.8,9.9,0);
      const arm=(sx)=>{const sh=gp(torso,sx*6.6,10.5,0);bx(sh,5.8,3,5.8,M.steel,0,.4,0);bx(sh,6.2,1,6.2,M.gold,0,1.6,0);bx(sh,4.4,6,4.4,M.coat,0,-3,0);
        const el=gp(sh,0,-5.5,0);bx(el,4,6,4,M.coatD,0,-3,0);bx(el,4.8,3.4,4.8,M.steel,0,-4.2,0);bx(el,5,.8,5,M.gold,0,-2.4,0);
        const hd=gp(el,0,-6,0);bx(hd,3.9,3,3.9,M.steelD,0,-.6,0);return[sh,el,hd]};
      [A.shL,A.elL,A.handL]=arm(1);[A.shR,A.elR,A.handR]=arm(-1);
      A.bow=gp(hips,0,0,0);A.tufts=[]; // dummy (agar applyPose sama)
      // pedang menyala di tangan kanan
      const sw=gp(A.handR,0,-1.5,0);A.sword=sw;sw.rotation.x=-.6;
      bx(sw,1.8,3.6,1.8,M.leath,0,0,0);bx(sw,7,1.4,2,M.gold,0,-2.2,0);bx(sw,1.8,1.8,1.8,M.gold,0,2.1,0);
      bx(sw,2.8,22,1,M.blade,0,-14,0);bx(sw,1.2,22,1.2,M.bladeC,0,-14,0);bx(sw,2.2,2,.9,M.bladeC,0,-26,0);bx(sw,1.4,1.6,.8,M.bladeC,0,-27.6,0);
      const glow=new THREE.Mesh(new THREE.BoxGeometry(5*S,26*S,2.4*S),new THREE.MeshBasicMaterial({color:0x7be0ff,transparent:true,opacity:.28,depthWrite:false}));glow.position.y=-14*S;sw.add(glow);A.glow=glow;
      A.swordTip=gp(sw,0,-27,0);
      A.setFace=k=>{faceM.map=A.tex[k];faceM.needsUpdate=true};
      root.traverse(o=>{if(o.isMesh)o.castShadow=true});
      return A;
    }
    /* bangun kedua karakter dengan daftar flash terpisah */
    return { S, V3, flashMats, mat, bx, gp, faceTex, buildArcher, Z, applyPose, knightFace, buildKnight };
  }

  function resolve(key) {
    if (!KINDS[key]) return { ok: false, reason: 'unknown-model', baseModelKey: key };
    return { ok: true, baseModelKey: key, type: 'duel-rig', kind: KINDS[key], name: INFO[key].name, role: INFO[key].role };
  }

  function create(THREE, key, opts) {
    var r = resolve(key);
    if (!r.ok) return r;
    if (!THREE || typeof THREE.Group !== 'function') return { ok: false, reason: 'three-unavailable', baseModelKey: key };
    if (typeof document === 'undefined') return { ok: false, reason: 'dom-unavailable', baseModelKey: key };
    var T = toolkit(THREE), A, J = T.Z(), disposed = false;
    T.flashMats.length = 0;
    A = r.kind === 'archer' ? T.buildArcher(key === 'pillager' ? 'pillager' : undefined) : T.buildKnight();
    A.root.name = 'character-base-' + key;
    T.applyPose(A, J);
    function setPose(patch) { Object.assign(J, patch || {}); T.applyPose(A, J); }
    function dispose() {
      if (disposed) return; disposed = true;
      A.root.traverse(function (o) {
        if (o.geometry && o.geometry.dispose) o.geometry.dispose();
        var m = o.material; (Array.isArray(m) ? m : m ? [m] : []).forEach(function (x) { if (x.map && x.map.dispose) x.map.dispose(); if (x.dispose) x.dispose(); });
      });
    }
    return {
      ok: true, requestedModelKey: key, baseModelKey: key, type: 'duel-rig', root: A.root, parts: {}, anchors: {},
      capabilities: { pose: true, procedural: true, duel: true }, gearConstraints: {}, bounds: { height: 2 },
      fallback: null, setPose: setPose, dispose: dispose, rig: A
    };
  }

  /* daftar ke UT.CharacterRigAdapter (rig palet tetap dilayani adapter aslinya) */
  function register() {
    var ad = UT.CharacterRigAdapter;
    if (!ad || ad.__duelRigs || typeof ad.resolve !== 'function' || typeof ad.create !== 'function') return false;
    var r0 = ad.resolve, c0 = ad.create;
    ad.resolve = function (key) { return KINDS[key] ? resolve(key) : r0.apply(ad, arguments); };
    ad.create = function (THREE, key, opts) { return KINDS[key] ? create(THREE, key, opts) : c0.apply(ad, arguments); };
    ad.__duelRigs = true;
    return true;
  }

  UT.DuelRigs = { keys: SKIN_KEYS, npc: ['pillager'], kinds: KINDS, info: INFO, resolve: resolve, create: create, toolkit: toolkit, register: register };
  /* character-data.js bisa dimuat sesudah file ini: coba lagi saat halaman selesai dimuat */
  if (!register() && root.addEventListener) root.addEventListener('load', register);
})(typeof window !== 'undefined' ? window : globalThis);
