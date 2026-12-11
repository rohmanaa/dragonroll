import '../core/page-shell.js';
import '../core/native.js';
import '../stores/item-catalog.js';
import '../stores/player-data.js';
import '../core/page-module.js';
import '../core/shared-gl.js';
import '../core/pretty-url.js';
import '../core/pages.js';
import '../core/spa-host.js';
import '../views/gameplay-loading.js';
import '../systems/ambience.js';
import '../systems/graphics-auto.js';
import '../views/play.js';
import '../gameplay/js/match-guard.js';
window.addEventListener('load',function(){ setTimeout(function(){ try{ window.UT.GameplayMatchGuard.reportAbandoned(); }catch(e){} },2500); });

UT.PageShell.renderBase({"frameGuard":false,"bootGuard":false,"commonCss":false});

try{ if(/[?&]perf=1/.test(location.search)||localStorage.getItem('ut:perf')==='1') import('../core/perf-hud.js'); }catch(e){}
