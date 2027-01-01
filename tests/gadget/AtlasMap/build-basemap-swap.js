/*
 * Regenerates basemap-swap-test.html.
 *
 *     node Gadgets/AtlasMap-harness/build-basemap-swap.js
 *
 * The REAL map-chrome.js and map-chrome-styles.css are inlined, not copied by
 * hand, so this exercises the file that ships. It has to inline rather than
 * <script src>: the preview pane serves local pages as data: URLs, where a
 * relative src has no base to resolve against.
 *
 * map-chrome.js is a ResourceLoader package file -- it require()s ./icons.json
 * and assigns module.exports -- so both are shimmed ahead of it.
 */
'use strict';

const fs = require( 'fs' );
const path = require( 'path' );
const root = path.join( __dirname, '..', '..' );
const read = ( p ) => fs.readFileSync( path.join( root, p ), 'utf8' );

const html = `<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8">
<title>Basemap swap — the real map-chrome.js</title>
<link rel="stylesheet" href="https://unpkg.com/leaflet@1.9.4/dist/leaflet.css">
<style>
${ read( 'Gadgets/AtlasMap/map-chrome-styles.css' ) }
body { margin:0; padding:12px; background:#111; color:#ddd;
       font:13px/1.45 -apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif; }
h1 { font-size:15px; margin:0 0 8px; color:#fff; }
.bar { display:flex; gap:6px; flex-wrap:wrap; align-items:center; margin-bottom:8px; }
button { background:#2a2a2a; color:#eee; border:1px solid #444; border-radius:4px;
         padding:5px 10px; cursor:pointer; font:inherit; }
#map { height:500px; border:1px solid #333; border-radius:4px; }
#state { color:#9c9; font:12px ui-monospace,Menlo,monospace; }
/* Only the tokens map-chrome.js actually reads. */
:root { --color-surface-0:#fff; --color-progressive:#5c7d1e;
        --color-base:#202122; --border-color-base:#c8ccd1; --color-surface-2:#fff;
        --color-surface-1:#f8f9fa; --color-subtle:#54595d; --color-placeholder:#72777d; }
:root.skin-theme-clientpref-night { --color-surface-0:#101418; --color-base:#eaecf0;
        --border-color-base:#404244; --color-surface-2:#27292d; --color-surface-1:#1b1d20; }
</style>
</head>
<body>
<h1>Basemap swap &mdash; exercising the real map-chrome.js</h1>
<div class="bar">
  <button data-z="4">z4 world</button>
  <button data-z="13">z13</button>
  <button data-z="14">z14 just below</button>
  <button data-z="15">z15 threshold</button>
  <button data-z="17">z17 park</button>
  <button id="theme">Toggle dark</button>
  <span id="state"></span>
</div>
<div id="map"></div>

<script src="https://unpkg.com/leaflet@1.9.4/dist/leaflet.js"><\/script>
<script>
var module = { exports: {} };
function require( p ) {
  if ( /icons\\.json$/.test( p ) ) {
    return { cdxIconFullscreen: '<path/>', cdxIconExitFullscreen: '<path/>' };
  }
  throw new Error( 'unexpected require: ' + p );
}
<\/script>

<!-- ==== the real Gadgets/AtlasMap/map-chrome.js ==== -->
<script>
${ read( 'Gadgets/AtlasMap/map-chrome.js' ) }
<\/script>

<script>
// NOT called \`chrome\` -- that is a browser global and assigning to it silently
// does nothing useful.
var mapChrome = module.exports;

// The smallest host that satisfies the contract in map-chrome.js's header.
function Host( el ) {
  this.el = el;
  this.rootClass = 'cp-imap';
  this.destroyed = false;
  this.renders = 0;
}
mapChrome.install( Host.prototype );
Host.prototype.readColors = function () {};
Host.prototype.render = function () { this.renders++; };

var el = document.getElementById( 'map' );
var host = new Host( el );
host.L = L;
host.map = L.map( el, { center: [ 28.41955, -81.57955 ], zoom: 4, maxZoom: 20 } );
host.marks = L.layerGroup().addTo( host.map );

// One pin in the gadget's own styling, to prove the invert never reaches it.
L.circleMarker( [ 28.4189, -81.5776 ], {
  radius: 5, weight: 2, color: '#fff', fillColor: '#e73235', fillOpacity: 1
} ).addTo( host.marks );

host.applyTiles();
host.watchBasemap();
host.addFullscreenControl();

function report() {
  var hosts = {};
  el.querySelectorAll( '.leaflet-tile-pane img.leaflet-tile' ).forEach( function ( t ) {
    try { var h = new URL( t.src ).host; hosts[ h ] = ( hosts[ h ] || 0 ) + 1; } catch ( e ) {}
  } );
  var pane = el.querySelector( '.leaflet-tile-pane' );
  var overlay = el.querySelector( '.leaflet-overlay-pane' );
  window.swapState = {
    zoom: host.map.getZoom(),
    tileKey: host.tileKey,
    invertClass: el.classList.contains( 'cp-map-tiles-inverted' ),
    tilePaneFilter: pane ? getComputedStyle( pane ).filter : null,
    overlayPaneFilter: overlay ? getComputedStyle( overlay ).filter : null,
    tileHosts: hosts,
    renders: host.renders
  };
  document.getElementById( 'state' ).textContent =
    'z' + window.swapState.zoom + '  ' + host.tileKey +
    '  inverted=' + window.swapState.invertClass +
    '  hosts=' + Object.keys( hosts ).join( ',' );
}
window.report = report;

document.querySelectorAll( '[data-z]' ).forEach( function ( b ) {
  b.onclick = function () { host.map.setZoom( Number( b.dataset.z ) ); };
} );
document.getElementById( 'theme' ).onclick = function () {
  document.documentElement.classList.toggle( 'skin-theme-clientpref-night' );
  setTimeout( report, 600 );
};
host.map.on( 'zoomend', function () { setTimeout( report, 600 ); } );
setTimeout( report, 1200 );
<\/script>
</body>
</html>
`;

fs.writeFileSync( path.join( __dirname, 'basemap-swap-test.html' ), html );
process.stdout.write( 'wrote basemap-swap-test.html\n' );
