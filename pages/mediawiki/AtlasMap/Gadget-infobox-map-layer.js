/*
 * infobox-map-layer.js
 *
 * The map in an infobox: every point in one scope -- a park's attractions, a
 * designer's, a manufacturer's, a company's parks -- drawn from data the page
 * already carries.
 *
 * Deliberately NOT the atlas's zoom tiers. Those exist because 7,600 points at
 * world zoom answers a question nobody asks; a scope here is 3 points (a small
 * park) to about 1,400 (Vekoma), which Leaflet draws at once without complaint.
 * So there is no fetch, no debounce and no cache: Module:Maps emitted the rows
 * into the article at parse time, both filters run over the array in memory,
 * and changing one costs nothing.
 *
 * A row is { p, n, k, t, s, h, a, y, x } -- see Module:Maps for what each
 * means.
 * n is present only where the article's Name differs from its title.
 */
'use strict';

var apiLayer = require( './atlas-map-api.js' );
var chrome = require( './map-chrome.js' );

var cssVar = chrome.cssVar;

var KINDS = [
	{ key: 'coaster', label: 'Coaster',     plural: 'Coasters'     },
	{ key: 'ride',    label: 'Ride',        plural: 'Rides'        },
	{ key: 'slide',   label: 'Water slide', plural: 'Water slides' },
	{ key: 'park',    label: 'Park',        plural: 'Parks'        },
];

var MAX_FIT_ZOOM = 15;
var FIT_PADDING = 24;

/**
 * What the lifecycle toggle asks, per Module:Maps spec.lifecycle.
 *
 * Two scopes, two questions. A park or a manufacturer asks whether the thing
 * runs today, and "Operating" means what it means on Coasterpedia:Map -- the
 * status literally reads "operating" -- so that one word means one thing across
 * the wiki. A park company asks something else: its infobox counts a park it
 * runs as Current unless the park is defunct, so a park under construction or
 * standing but not operating is current, and the map has to divide its pins the
 * same way or it contradicts the counts above it.
 *
 * `defunct` is tested literally because no Status column on the wiki holds a
 * wikilinked one (checked across Amusement_Parks, Roller_Coasters and Rides);
 * Module:Maps lowercases the value and passes it through otherwise.
 */
var LIFECYCLE = {
	operating: {
		label: 'Operating',
		past: function ( row ) { return row.s !== 'operating'; },
	},
	current: {
		label: 'Current',
		past: function ( row ) { return row.s === 'defunct'; },
	},
};

var DEFAULT_LIFECYCLE = 'operating';

function lifecycleOf( name ) {
	return LIFECYCLE[ name ] || LIFECYCLE[ DEFAULT_LIFECYCLE ];
}

/**
 * Is this point past, within its scope?
 *
 * Two ways to be: the module said so -- a coaster's past location, a park the
 * company no longer runs but which still stands -- or the point's own status
 * says so, which is the half the scope's lifecycle decides.
 *
 * @param {Object} row
 * @param {string} [lifecycle]
 * @return {boolean}
 */
function isHistoric( row, lifecycle ) {
	return row.h === 1 || lifecycleOf( lifecycle ).past( row );
}

function InfoboxMap( el, options ) {
	this.el = el;
	this.rootClass = 'cp-imap';
	this.rows = options.rows || [];
	// The restrictive end of the lifecycle axis, whatever this scope calls it.
	this.status = options.status || 'current';
	this.lifecycle = options.lifecycle || DEFAULT_LIFECYCLE;
	this.active = options.active || { coaster: true, ride: true, slide: true, park: true };
	this.onState = options.onState || function () {};
	this.destroyed = false;
	// Consumed by the next render(), and set again only by a filter change or by
	// fullscreen. So the map frames itself when it first draws and whenever the
	// reader asks a different question -- and never yanks itself back from where
	// they panned it, because panning does not set it.
	this.refit = true;
}

chrome.install( InfoboxMap.prototype );

InfoboxMap.prototype.readColors = function () {
	var el = this.el.closest( '.' + this.rootClass ) || this.el;
	this.colors = {
		// The three attraction colours are the atlas's, sampled from the wiki's
		// own map pins; a park takes the brand accent, and a square to carry the
		// distinction the green cannot. Both re-read on a theme change.
		coaster: cssVar( el, '--cp-atlas-coaster', '#e73235' ),
		ride:    cssVar( el, '--cp-atlas-ride', '#f38f1a' ),
		slide:   cssVar( el, '--cp-atlas-slide', '#3b6db4' ),
		park:    cssVar( el, '--color-progressive', '#5c7d1e' ),
		ground:  cssVar( el, '--color-surface-0', '#fff' ),
	};
};

InfoboxMap.prototype.init = function () {
	var self = this;
	return apiLayer.ensureLeaflet().then( function ( L ) {
		if ( self.destroyed ) { return; }
		self.L = L;
		self.readColors();

		self.map = L.map( self.el, {
			worldCopyJump: true,
			// 0, not the atlas's 2. A scope can span the planet -- ProSlide has
			// slides on five continents -- and this map is ~200px tall once the
			// control band has taken its share. At z2 the whole world is 1024px
			// tall, so fitBounds could not fit that scope however hard it tried
			// and clamped to a Mediterranean-ish crop of it. z0 lets it pick the
			// zoom the data actually needs.
			minZoom: 0,
			maxZoom: 18,
			// Left ON, which is Leaflet's default and what the Cargo map did.
			// It was briefly disabled here on the theory that a 250px map in an
			// article is something you scroll past rather than into -- but that
			// silently took away a control readers already had on every map on
			// the wiki, and a reader who puts the pointer on a map and turns the
			// wheel means to zoom it.
			scrollWheelZoom: true,
		} ).setView( [ 20, 0 ], 2 );

		self.applyTiles();
		self.watchBasemap();

		self.marks = L.layerGroup().addTo( self.map );
		// topleft: in the narrow column the map's own controls have the
		// top-right corner, and a control that moves between layouts is worse
		// than one that is consistently somewhere else.
		self.addFullscreenControl( 'topleft' );
		self.addLegendControl();
		self.watchBar();

		// getBounds is degenerate until Leaflet knows the container size, and a
		// fit before then frames nothing -- which is what happens inside a
		// collapsed infobox section that gets its size late.
		self.map.whenReady( function () {
			self.map.invalidateSize();
			self.render();
		} );
	} );
};

/** Entering or leaving fullscreen is a new frame to fill, so re-fit the points. */
InfoboxMap.prototype.onFullscreen = function () {
	this.refit = true;
};

InfoboxMap.prototype.setActive = function ( active ) {
	this.active = active;
	this.closeMarkPopup();
	this.refitIfEmptied();
	this.render();
};

InfoboxMap.prototype.setStatus = function ( status ) {
	this.status = status;
	this.closeMarkPopup();
	this.refitIfEmptied();
	this.render();
};

/** The rows the status toggle alone admits -- what the facet counts are of. */
InfoboxMap.prototype.byStatus = function () {
	if ( this.status === 'all' ) { return this.rows; }
	var self = this;
	return this.rows.filter( function ( row ) {
		return !isHistoric( row, self.lifecycle );
	} );
};

InfoboxMap.prototype.visible = function () {
	var self = this;
	return this.byStatus().filter( function ( row ) { return self.active[ row.t ]; } );
};

InfoboxMap.prototype.render = function () {
	if ( this.destroyed || !this.map ) { return; }
	var self = this;
	var L = this.L;
	var rows = this.visible();

	this.marks.clearLayers();

	rows.forEach( function ( row ) {
		var color = self.colors[ row.t ] || self.colors.park;
		var historic = isHistoric( row, self.lifecycle );
		// One channel, one meaning. Colour is already carrying the type, so
		// lifecycle takes the fill: solid is current -- in whatever sense this
		// scope means it -- and hollow is part of the record. That also keeps the reserved green/orange/red out of a
		// map where they would collide with the type colours.
		var style = {
			radius: historic ? 4.5 : 5,
			weight: 2,
			color: historic ? color : self.colors.ground,
			fillColor: historic ? self.colors.ground : color,
			fillOpacity: 1,
		};
		var mark = row.t === 'park' ?
			chrome.squareMarker( L, [ row.y, row.x ], style ) :
			L.circleMarker( [ row.y, row.x ], style );
		self.bindMark( mark, row.p,
			self.tooltipHtml( row, historic ), self.tooltipHtml( row, historic, true ) );
		self.marks.addLayer( mark );
	} );

	if ( this.refit ) {
		this.refit = false;
		this.fit( rows );
	}


	var counts = {};
	this.byStatus().forEach( function ( row ) {
		counts[ row.t ] = ( counts[ row.t ] || 0 ) + 1;
	} );
	this.onState( { counts: counts, visible: rows.length } );
};

/** The control block, once Vue has rendered it over the canvas. */
InfoboxMap.prototype.bar = function () {
	var root = this.el.closest( '.' + this.rootClass );
	return root && root.querySelector( '.cp-imap-bar' );
};

/**
 * Publish the band's height for the stylesheet.
 *
 * Only the top layout needs it -- the canvas basis adds it so the container
 * ends up as tall as it was when the band was in flow, and Leaflet's corners
 * clear it -- but it is cheap and harmless in the column, where the rules that
 * read it are overridden anyway.
 *
 * Measured rather than assumed, because the band wraps: one line at 720px,
 * three on a phone with three types and a status toggle.
 */
InfoboxMap.prototype.measureBar = function () {
	var root = this.el.closest( '.' + this.rootClass );
	var box = this.barBox();
	if ( !root || !box ) { return; }
	root.style.setProperty( '--cp-imap-bar-h', box.h + 'px' );
};

/**
 * The band's size, or null while the map key is hidden.
 *
 * Null rather than 0x0 on purpose: hidden is not "the band shrank". Writing a
 * zero height through would shrink the canvas by exactly the band -- the map
 * would get SMALLER on being told to get out of the way, and everything below
 * it on the page would jump up. Hiding reveals more map; it does not resize
 * the box, and it does not change what the fit has to keep clear.
 *
 * @return {Object|null} { w, h }
 */
InfoboxMap.prototype.barBox = function () {
	var root = this.el.closest( '.' + this.rootClass );
	var bar = this.bar();
	if ( !root || !bar || root.hasAttribute( 'data-legend-hidden' ) ) { return null; }
	return { w: bar.offsetWidth, h: bar.offsetHeight };
};

/**
 * Follow the band rewrapping.
 *
 * A window resize can take the band from one line to two, which changes both
 * the height the canvas has to carry and the space the fit has to keep clear.
 * This is also what rescues a map that was sized late -- inside a collapsed
 * infobox section, say -- where the first fit ran against a degenerate box.
 *
 * It must NOT react to the map key being hidden and shown, which is also a
 * resize as far as the observer is concerned. Re-framing there sent the map
 * sideways every time the key was toggled: hidden, reserved() has no block to
 * keep clear and the nudge re-centres the points; shown, it reserves the column again and
 * they slide back. So the guard is the band's own measured size -- rewrapping
 * changes it, and toggling visibility does not.
 */
InfoboxMap.prototype.watchBar = function () {
	var self = this;
	var bar = this.bar();
	if ( !bar || !window.ResizeObserver ) {
		this.measureBar();
		return;
	}
	// Measured now, not left to the observer: its first callback sees the size
	// lastBar already holds and returns, so the wide layout's --cp-imap-bar-h was
	// never written and Leaflet's corner stack sat under the band.
	this.measureBar();
	this.lastBar = this.barBox();
	this.barObserver = new window.ResizeObserver( function onBar() {
		if ( self.destroyed ) { return; }
		// A chip animating its width resizes the narrow column every frame, and
		// re-fitting on each drifts the map. Wait for it to settle, then fit once.
		if ( bar.querySelector( '[data-cp-resizing]' ) ) {
			clearTimeout( self.barSettle );
			self.barSettle = setTimeout( onBar, chrome.RESIZE_MS + 10 );
			return;
		}
		var box = self.barBox();
		var last = self.lastBar;
		// Hidden, or the same shape it already was: nothing the map depends on
		// has moved.
		if ( !box || ( last && box.w === last.w && box.h === last.h ) ) { return; }
		self.lastBar = box;
		self.measureBar();
		self.map.invalidateSize();
		self.refit = true;
		self.render();
	} );
	this.barObserver.observe( bar );
};

/**
 * Frame the points.
 *
 * A scope with a single point -- most park maps, and every travelling
 * attraction -- would otherwise fit to z18, close enough to see the queue rails
 * and nothing to orient by.
 *
 * Only Leaflet's own furniture is kept clear: the zoom / fullscreen / map-key
 * stack down the left and the attribution along the bottom. Both are small, so
 * the framing still reads as centred, and neither can be dismissed -- a point
 * under them is one the reader can neither see nor click.
 *
 * The control block is deliberately NOT kept clear. Two goes at it both came
 * out worse than the overlap they fixed: as fitBounds padding it shoved a park
 * that would have fitted anywhere into the strip beside the column, and as a
 * post-fit nudge it pushed a wide scope -- a manufacturer's world map -- down
 * below the block and left a band of empty ocean above it. The block is 200px
 * on a 400px map; there is no framing that hides from it and still looks
 * centred. It is also the one piece of chrome the reader can put away, which is
 * what the map-key control in the left stack is for.
 *
 * @param {Array} rows
 */
InfoboxMap.prototype.fit = function ( rows ) {
	if ( !rows.length ) { return; }
	var latLngs = rows.map( function ( row ) { return [ row.y, row.x ]; } );
	this.map.fitBounds( this.L.latLngBounds( latLngs ), {
		paddingTopLeft: [ this.span( '.leaflet-top.leaflet-left', 'x' ) + FIT_PADDING, FIT_PADDING ],
		paddingBottomRight: [ FIT_PADDING, this.span( '.leaflet-control-attribution', 'y' ) + FIT_PADDING ],
		maxZoom: MAX_FIT_ZOOM,
		animate: false,
	} );
};

/** A piece of chrome's rendered width or height, 0 while it is not shown. */
InfoboxMap.prototype.span = function ( selector, axis ) {
	var root = this.el.closest( '.' + this.rootClass );
	var el = root && root.querySelector( selector );
	if ( !el || el.offsetParent === null ) { return 0; }
	var r = el.getBoundingClientRect();
	return Math.round( axis === 'x' ? r.width : r.height );
};

/**
 * What a popup's autopan keeps clear.
 *
 * Unlike the fit, the popup DOES clear the control block. The block sits over
 * the whole map pane, popup included, and a popup is one point the reader just
 * asked about -- moving the map a little to show it is the answer, not a twitch.
 * The block is along the top in the wide layout and down the right in the
 * narrow one (--cp-imap-fit).
 */
InfoboxMap.prototype.popupPadding = function () {
	var gap = 8;
	var inner = this.el.closest( '.cp-imap-inner' );
	var column = inner && getComputedStyle( inner ).getPropertyValue( '--cp-imap-fit' ).trim() === 'right';
	var box = this.barBox();
	return {
		topLeft: [
			this.span( '.leaflet-top.leaflet-left', 'x' ) + gap,
			( box && !column ? box.h : 0 ) + gap,
		],
		bottomRight: [
			( box && column ? box.w : 0 ) + gap,
			this.span( '.leaflet-control-attribution', 'y' ) + gap,
		],
	};
};

/**
 * Re-frame only if the filter has left nothing to look at.
 *
 * Re-fitting on every filter change moved the map a few pixels each time, which
 * reads as a twitch rather than as an answer -- the points that remain are
 * where they always were. But switching a type off can empty the view
 * completely on a scope whose kinds sit in different places, and a map showing
 * nothing after a press reads as broken. So: leave it alone unless nothing
 * visible is still on screen.
 */
InfoboxMap.prototype.refitIfEmptied = function () {
	if ( !this.map ) { return; }
	var rows = this.visible();
	if ( !rows.length ) { return; }
	var bounds = this.map.getBounds();
	var onScreen = rows.some( function ( row ) {
		return bounds.contains( [ row.y, row.x ] );
	} );
	if ( !onScreen ) { this.refit = true; }
};

InfoboxMap.prototype.kindLabel = function ( key ) {
	for ( var i = 0; i < KINDS.length; i++ ) {
		if ( KINDS[ i ].key === key ) { return KINDS[ i ].label; }
	}
	return key;
};

/**
 * Named, never colour alone: a hollow ring has to read without mapping it back
 * to a legend, so the status is spelled out under the title.
 *
 * @param {Object} row
 * @param {boolean} historic
 * @param {boolean} [link]  the popup's version: the title goes to the article
 * @return {string}
 */
InfoboxMap.prototype.tooltipHtml = function ( row, historic, link ) {
	var meta = [ this.kindLabel( row.t ) ];
	// row.k is the point's context -- a park for an attraction, a country for a
	// park. On the article that context names, every point would repeat the
	// title the reader is already looking at.
	if ( row.k && row.k !== mw.config.get( 'wgTitle' ) ) { meta.push( row.k ); }
	// a === 1 says the pin is not the thing's own point. Worth saying for an
	// attraction -- "park location" tells the reader the ride is somewhere in
	// that park rather than on that spot, which is a real difference to anyone
	// reading a pin. Not worth saying for a park: the point is derived from the
	// rides inside it, which lands on the park either way, so naming the
	// derivation only asks the reader to care how the sausage was made.
	if ( row.a === 1 && row.t !== 'park' ) { meta.push( 'park location' ); }

	var state = row.s ? row.s.charAt( 0 ).toUpperCase() + row.s.slice( 1 ) : null;
	// h === 1 says the module knows something the status does not: the point is
	// a place this subject USED to be, whatever the page's own status now says.
	if ( row.h === 1 && row.s !== 'relocated' ) {
		state = state ? state + ' · formerly' : 'Formerly';
	}

	// Name where the article has one that differs, title otherwise. A title
	// carries a disambiguator the map does not need -- "Cheetah Chase (Holiday
	// World & Splashin' Safari)" above a line that already says the park. The
	// link still goes to row.p; only what the reader sees changes.
	return chrome.titleHtml( row.n || row.p, link && row.p ) +
		'<div class="meta">' + mw.html.escape( meta.join( ' · ' ) ) + '</div>' +
		( state ?
			'<div class="meta cp-imap-state' + ( historic ? ' is-historic' : '' ) + '">' +
				mw.html.escape( state ) + '</div>' :
			'' );
};

InfoboxMap.prototype.destroy = function () {
	this.destroyed = true;
	if ( this.barObserver ) { this.barObserver.disconnect(); }
	clearTimeout( this.barSettle );
	this.teardownChrome();
	if ( this.map ) { this.map.remove(); }
};

module.exports = InfoboxMap;
module.exports.KINDS = KINDS;
module.exports.isHistoric = isHistoric;
module.exports.lifecycleOf = lifecycleOf;
