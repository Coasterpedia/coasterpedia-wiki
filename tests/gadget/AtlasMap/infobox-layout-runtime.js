/*
 * The runtime for infobox-layout.html — a stand-in for infobox-map-layer.js,
 * not a copy of it. It repeats only the three things the stylesheet has to
 * agree with: fitPadding()'s choice of edge, measureBar()'s refusal to write a
 * height while the key is hidden, and watchBar()'s guard against re-framing on
 * a visibility change rather than a rewrap.
 *
 * Each map then reports what a screenshot cannot: which layout the container
 * query picked, whether the box keeps its height when the key is hidden, and
 * whether the view survives a hide-and-show round trip.
 */
var PTS=[[56.14710,10.19280],[56.14650,10.19410],[56.14620,10.19440],[56.14580,10.19320],[56.14752,10.19248]];
var LAYERS='<path d="M10 2.6 17.6 7 10 11.4 2.4 7z" fill="currentColor"/><path d="M3 10.4 10 14.5l7-4.1M3 13.5 10 17.6l7-4.1" fill="none" stroke="currentColor" stroke-width="1.4" stroke-linecap="round" stroke-linejoin="round"/>';
function cssVar(el,n,f){var v=getComputedStyle(el).getPropertyValue(n);return (v&&v.trim())||f;}
Array.prototype.forEach.call(document.querySelectorAll('.cp-imap'),function(root){
  var canvas=root.querySelector('.cp-imap-canvas'), bar=root.querySelector('.cp-imap-bar');
  root.style.setProperty('--cp-imap-bar-h', bar.offsetHeight+'px');
  var map=L.map(canvas,{minZoom:0,maxZoom:18,scrollWheelZoom:false}).setView([56.1466,10.1936],16);
  L.tileLayer('https://tile.openstreetmap.org/{z}/{x}/{y}.png',{maxNativeZoom:19}).addTo(map);
  root.classList.add('cp-map-tiles-inverted');
  PTS.forEach(function(p){L.circleMarker(p,{radius:5,weight:2,color:'#111',fillColor:cssVar(root,'--cp-atlas-coaster','#e73235'),fillOpacity:1}).addTo(map);});
  var Fs=L.Control.extend({options:{position:'topleft'},onAdd:function(){var w=L.DomUtil.create('div','leaflet-bar cp-map-fs');var a=L.DomUtil.create('a','',w);a.href='#';a.innerHTML='<svg width="20" height="20" viewBox="0 0 20 20"><path fill="currentColor" d="M2 2h6v2H4v4H2V2zm10 0h6v6h-2V4h-4V2zM4 12v4h4v2H2v-6h2zm12 0h2v6h-6v-2h4v-4z"/></svg>';return w;}});
  map.addControl(new Fs());
  var Lg=L.Control.extend({options:{position:'topleft'},onAdd:function(){var w=L.DomUtil.create('div','leaflet-bar cp-map-legend');var a=L.DomUtil.create('a','',w);a.href='#';a.setAttribute('role','button');a.innerHTML='<svg width="20" height="20" viewBox="0 0 20 20">'+LAYERS+'</svg>';
    L.DomEvent.on(a,'click',function(e){L.DomEvent.stop(e);var h=root.toggleAttribute('data-legend-hidden');w.classList.toggle('is-off',h);a.setAttribute('aria-pressed',h?'false':'true');});return w;}});
  map.addControl(new Lg());
  function barBox(){ return root.hasAttribute('data-legend-hidden') ? null : {w:bar.offsetWidth,h:bar.offsetHeight}; }
  function span(sel,axis){var el=root.querySelector(sel); if(!el||el.offsetParent===null){return 0;}
    var r=el.getBoundingClientRect(); return Math.round(axis==='x'?r.width:r.height); }
  // Only Leaflet's own furniture is kept clear. The control block is not: no
  // framing hides from a 200px block on a 400px map and still looks centred,
  // and it is the one piece of chrome the reader can put away.
  function fit(){
    map.fitBounds(L.latLngBounds(PTS),{
      paddingTopLeft:[span('.leaflet-top.leaflet-left','x')+24, 24],
      paddingBottomRight:[24, span('.leaflet-control-attribution','y')+24],
      maxZoom:15,animate:false});
    return cssVar(root.querySelector('.cp-imap-inner')||root,'--cp-imap-fit','top').trim();
  }
  // watchBar()'s guard: a hide or a show is a resize too, and re-framing on one
  // sent the map sideways every time the key was toggled.
  var lastBar=barBox();
  if(window.ResizeObserver){ new ResizeObserver(function(){
    var box=barBox(); if(!box||(lastBar&&box.w===lastBar.w&&box.h===lastBar.h)){return;}
    lastBar=box; root.style.setProperty('--cp-imap-bar-h',box.h+'px'); map.invalidateSize(); fit();
  }).observe(bar); }
  map.whenReady(function(){
    map.invalidateSize();
    var side=fit(), r=bar.getBoundingClientRect();
    // Height, and the view, across a hide-and-show round trip. Both have to be
    // untouched: hiding the key reveals more map, it does not move or resize it.
    var c0=map.getCenter(), z0=map.getZoom();
    var h0=Math.round(root.getBoundingClientRect().height);
    root.setAttribute('data-legend-hidden','');
    var h1=Math.round(root.getBoundingClientRect().height);
    root.removeAttribute('data-legend-hidden');
    setTimeout(function(){
      var c1=map.getCenter(), z1=map.getZoom();
      var moved=z0!==z1||Math.abs(c0.lat-c1.lat)>1e-9||Math.abs(c0.lng-c1.lng)>1e-9;
      // Does any mark land under chrome the reader cannot see or click through?
      var boxes=[].slice.call(root.querySelectorAll('.leaflet-top.leaflet-left,.leaflet-control-attribution'))
        .map(function(el){return el.getBoundingClientRect();});
      var buried=PTS.filter(function(p){
        var q=map.latLngToContainerPoint(p), c=canvas.getBoundingClientRect();
        return boxes.some(function(b){return q.x+c.left>=b.left-5&&q.x+c.left<=b.right+5&&
          q.y+c.top>=b.top-5&&q.y+c.top<=b.bottom+5;});
      }).length;
      document.getElementById('out-'+root.id).textContent=
        '--cp-imap-fit='+side+' · bar '+Math.round(r.width)+'x'+Math.round(r.height)+
        ' · canvas '+Math.round(canvas.getBoundingClientRect().height)+'px'+
        ' · height '+h0+'/'+h1+'px '+(h0===h1?'✓':'✗ CHANGES')+
        ' · view '+(moved?'✗ MOVES':'✓ holds')+
        ' · under Leaflet chrome '+(buried?'✗ '+buried:'✓ none');
    },250);
  });
});
