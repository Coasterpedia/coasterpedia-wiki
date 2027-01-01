/*
 * map-chrome.js
 *
 * Everything both maps in this gadget do the same way: pick the basemap that
 * matches the reader's theme AND the current zoom, follow them changing either,
 * and expand in place.
 *
 * These were atlas-map-layer.js's own methods until the infobox map needed all
 * three of them. They are mixed into a layer's prototype by install(), and they
 * expect the host to provide:
 *
 *   this.el          the map container element
 *   this.rootClass   the class on the element fullscreen re-parents ('cp-atlas')
 *   this.L           Leaflet, once ensureLeaflet() has resolved
 *   this.map         the Leaflet map
 *   this.marks       the layer group -- only tested for existence, as the
 *                    "has drawn at least once" signal
 *   this.destroyed   set by the host's destroy()
 *   this.readColors()  re-read the CSS custom properties
 *   this.render()      redraw
 *   this.popupPadding()  optional; { topLeft, bottomRight } the popup's autopan
 *                      keeps clear
 */
'use strict';

var icons = require( './icons.json' );

/*
 * Two basemaps, chosen by zoom.
 *
 * Esri's Canvas pair is a deliberately bare backdrop -- it strips POIs, most
 * buildings and anything decorative so the pins dominate. That is right when
 * the map is showing a country or a continent, and wrong the moment a reader
 * is looking at one park: over Magic Kingdom it draws a few paths and some
 * terrain, losing the coaster tracks, the monorail and every building.
 *
 * So past DETAIL_MIN_ZOOM the basemap switches to OSM's standard style, which
 * renders attraction=roller_coaster, railway=monorail and the rest. That was
 * checked rather than assumed: neither of the free vector schemas carries ride
 * geometry at all (OpenMapTiles keeps rides only as label Points; shortbread
 * drops them entirely), and CARTO's styles do not draw tracks either, so
 * osm-carto is the only source that has what a coaster wiki wants.
 *
 * OSM has no dark variant, hence the inversion in map-chrome-styles.css.
 */
var ESRI = 'https://server.arcgisonline.com/ArcGIS/rest/services/Canvas/';
var CANVAS = {
	dark:  { base: 'World_Dark_Gray_Base', ref: 'World_Dark_Gray_Reference' },
	light: { base: 'World_Light_Gray_Base', ref: 'World_Light_Gray_Reference' },
};
var CANVAS_ATTR = 'Esri, HERE, Garmin, &copy; OpenStreetMap contributors';

var DETAIL_MIN_ZOOM = 11;

// The one line to change if OSM's tile usage policy becomes a problem at this
// wiki's volume, or a proxy/cache is put in front of it.
var DETAIL_URL = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
var DETAIL_ATTR = '&copy; <a href="https://www.openstreetmap.org/copyright">' +
	'OpenStreetMap</a> contributors';
var DETAIL_MAX_NATIVE = 19;

/**
 * Is the reader in dark mode?
 *
 * Citizen writes the preference onto <html>: -night and -black are explicit
 * dark, -day is explicit light, and -os (the default) defers to the system. A
 * skin that sets nothing at all falls through to the system too, which matches
 * the stylesheet, where light is the default and dark is opted into.
 *
 * @return {boolean}
 */
function prefersDark() {
	var cl = document.documentElement.classList;
	if ( cl.contains( 'skin-theme-clientpref-night' ) ||
		cl.contains( 'skin-theme-clientpref-black' ) ) {
		return true;
	}
	if ( cl.contains( 'skin-theme-clientpref-day' ) ) {
		return false;
	}
	return !!( window.matchMedia && window.matchMedia( '(prefers-color-scheme: dark)' ).matches );
}

// Read off the map's own element rather than <html>, so a map's own type
// colours -- the only tokens either map still declares for itself -- resolve
// alongside Citizen's. Citizen's are on :root and inherit down to here either
// way.
//
// The values come back in whatever form the token holds, which for Citizen is
// oklch(). That is fine in an SVG fill/stroke in every browser that can render
// the skin at all: the whole Citizen palette is oklch, so a browser that
// cannot parse it has lost the wiki, not just the map.
function cssVar( el, name, fallback ) {
	var v = getComputedStyle( el ).getPropertyValue( name );
	return ( v && v.trim() ) || fallback;
}

function svgIcon( path ) {
	return '<svg xmlns="http://www.w3.org/2000/svg" width="20" height="20" ' +
		'viewBox="0 0 20 20" aria-hidden="true">' + path + '</svg>';
}

/*
 * A park's mark: a square, never a fourth hue. Park green cannot be told from
 * ride orange under protanopia, so shape is what separates it (DR-001).
 *
 * Same area as the disc it stands beside, stroke included, so it does not read
 * as the bigger mark. Filled like the discs, which keeps hollow meaning historic.
 * Drawn through the SVG renderer's own _setPath; a canvas renderer has none, and
 * falls back to a disc rather than drawing nothing.
 */
var SQUARE_SIDE = Math.sqrt( Math.PI );
var SquareMarker = null;

function squareMarker( L, latLng, options ) {
	if ( !SquareMarker ) {
		SquareMarker = L.CircleMarker.extend( {
			_updatePath: function () {
				if ( !this._renderer._setPath ) {
					return L.CircleMarker.prototype._updatePath.call( this );
				}
				var w = this.options.stroke ? this.options.weight : 0;
				var h = ( this._radius + w / 2 ) * SQUARE_SIDE / 2 - w / 2;
				var p = this._point;
				this._renderer._setPath( this, this._empty() ? 'M0 0' :
					'M' + ( p.x - h ) + ',' + ( p.y - h ) +
					'h' + 2 * h + 'v' + 2 * h + 'h' + -2 * h + 'z' );
			},
		} );
	}
	return new SquareMarker( latLng, options );
}

/**
 * A tooltip or popup's first line: bold in a tooltip, the link in a popup.
 *
 * @param {string} name   what the reader sees
 * @param {string|false} [page]  link target; omit for the tooltip
 * @return {string}
 */
function titleHtml( name, page ) {
	return page ?
		'<a class="cp-map-pop__title" href="' + mw.html.escape( mw.util.getUrl( page ) ) + '">' +
			mw.html.escape( name ) + '</a>' :
		'<b>' + mw.html.escape( name ) + '</b>';
}

function canHover() {
	return !!( window.matchMedia && window.matchMedia( '(hover: hover)' ).matches );
}

var chrome = {};

/**
 * Make a mark readable before it is followed.
 *
 * A mouse hovers, so the tooltip has already said what the mark is and a click
 * goes straight to the article. A finger cannot hover, so a tap opens a popup
 * whose title is the link instead -- navigating on tap meant a phone could not
 * find out what a mark was without leaving the page. Decided per click from the
 * pointer that made it, not per device: a touchscreen laptop gets both.
 *
 * Only touch gets the popup. On a mouse it read as the tooltip jumping from the
 * cursor to the mark and pinning there.
 *
 * @param {Object} mark     a Leaflet path layer
 * @param {string} page     the mark's article
 * @param {string} tipHtml
 * @param {string} popHtml  the same, with the title as a link
 * @return {Object} mark
 */
chrome.bindMark = function ( mark, page, tipHtml, popHtml ) {
	var self = this;
	this.watchPointer();
	if ( canHover() ) {
		mark.bindTooltip( tipHtml, { className: 'cp-map-tip', sticky: true } );
		mark.on( 'tooltipopen', function () {
			if ( self.popupKey === page && self.popup && self.map.hasLayer( self.popup ) ) {
				mark.closeTooltip();
			}
		} );
	}
	// Registered after bindTooltip's own click handler, so the tooltip that
	// handler opens on a tap is closed again rather than stacked under the popup.
	mark.on( 'click', function ( e ) {
		var ev = e.originalEvent || {};
		var type = ev.pointerType || self.lastPointer;
		if ( type !== 'touch' ) {
			var url = mw.util.getUrl( page );
			if ( ev.metaKey || ev.ctrlKey ) {
				window.open( url, '_blank' );
			} else {
				window.location.href = url;
			}
			return;
		}
		mark.closeTooltip();
		self.openMarkPopup( mark.getLatLng(), page, popHtml );
	} );
	return mark;
};

/**
 * Remember what kind of pointer last pressed on the map.
 *
 * A click's own pointerType is the answer where the browser gives one; Safari's
 * click is a plain MouseEvent, so the pointerdown before it has to say.
 */
chrome.watchPointer = function () {
	if ( this.pointerListener ) { return; }
	var self = this;
	this.pointerListener = function ( e ) { self.lastPointer = e.pointerType; };
	this.el.addEventListener( 'pointerdown', this.pointerListener, true );
};

/**
 * One popup per map, opened ON the map rather than bound to a mark.
 *
 * A bound popup closes when its mark is removed, and the atlas clears and
 * redraws every mark on moveend -- including the moveend the popup's own
 * autopan causes, which shut it the instant it opened.
 */
chrome.openMarkPopup = function ( latLng, key, html ) {
	if ( !this.popup ) {
		this.popup = this.L.popup( {
			className: 'cp-map-pop',
			minWidth: 170,
			maxWidth: 240,
			offset: [ 0, -4 ],
		} );
	}
	// Whatever chrome the host floats over the canvas, since the popup pane sits
	// under it.
	var pad = this.popupPadding ? this.popupPadding() : null;
	this.popup.options.autoPanPaddingTopLeft = pad ? pad.topLeft : [ 8, 8 ];
	this.popup.options.autoPanPaddingBottomRight = pad ? pad.bottomRight : [ 8, 8 ];
	this.popupKey = key;
	this.popup.setLatLng( latLng ).setContent( html ).openOn( this.map );
};

/** A filter change can take the popup's mark away; do not leave it pointing at nothing. */
chrome.closeMarkPopup = function () {
	if ( this.map && this.popup ) { this.map.closePopup( this.popup ); }
};

/**
 * Point the basemap at the right source for this zoom and this theme.
 *
 * Cheap to call as often as you like -- it returns immediately unless the
 * combination has actually changed, which is what lets it hang off both zoomend
 * and the theme watcher.
 *
 * Esri's canvas basemaps have no tiles past z16; maxNativeZoom keeps the deeper
 * levels usable by upscaling z16 rather than serving nothing, which is what
 * turned the last two zoom steps black. The detail basemap takes over well
 * before that now, so the upscaling only matters if DETAIL_MIN_ZOOM is raised.
 */
chrome.applyTiles = function () {
	var L = this.L;
	var dark = prefersDark();
	var detail = this.map.getZoom() >= DETAIL_MIN_ZOOM;
	var key = ( detail ? 'detail' : 'canvas' ) + ( dark ? ':dark' : ':light' );
	if ( this.tileKey === key ) { return; }
	this.tileKey = key;

	if ( this.baseTiles ) { this.map.removeLayer( this.baseTiles ); this.baseTiles = null; }
	if ( this.refTiles ) { this.map.removeLayer( this.refTiles ); this.refTiles = null; }

	if ( detail ) {
		this.baseTiles = L.tileLayer( DETAIL_URL, {
			attribution: DETAIL_ATTR, maxNativeZoom: DETAIL_MAX_NATIVE, maxZoom: 20,
		} ).addTo( this.map );
	} else {
		var set = CANVAS[ dark ? 'dark' : 'light' ];
		this.baseTiles = L.tileLayer( ESRI + set.base + '/MapServer/tile/{z}/{y}/{x}', {
			attribution: CANVAS_ATTR, maxNativeZoom: 16, maxZoom: 20,
		} ).addTo( this.map );
		this.refTiles = L.tileLayer( ESRI + set.ref + '/MapServer/tile/{z}/{y}/{x}', {
			maxNativeZoom: 16, maxZoom: 20, opacity: 0.85,
		} ).addTo( this.map );
	}

	// Only the detail tiles are inverted, and only in dark mode -- the Canvas
	// pair has a real dark variant and must never be filtered. The class goes on
	// the map container; the stylesheet targets the tile pane inside it, so the
	// markers and any overlay keep the colours we chose for them.
	this.el.classList.toggle( 'cp-map-tiles-inverted', detail && dark );

	// Marker colours come from CSS custom properties, which have already been
	// re-stepped by the time this runs, so re-read them and redraw.
	this.readColors();
	if ( this.marks ) { this.render(); }
};

/**
 * Keep the basemap correct as the reader changes theme OR zoom.
 *
 * Citizen's theme toggle rewrites the class on <html> with no event of its own,
 * so watch the attribute; -os additionally has to follow the OS switching
 * underneath it. Zoom is the other half now that the basemap depends on it.
 */
chrome.watchBasemap = function () {
	var self = this;
	var apply = function () {
		if ( !self.destroyed ) { self.applyTiles(); }
	};

	this.map.on( 'zoomend', apply );

	this.themeObserver = new MutationObserver( apply );
	this.themeObserver.observe( document.documentElement, {
		attributes: true, attributeFilter: [ 'class' ],
	} );

	if ( window.matchMedia ) {
		this.themeQuery = window.matchMedia( '(prefers-color-scheme: dark)' );
		if ( this.themeQuery.addEventListener ) {
			this.themeQuery.addEventListener( 'change', apply );
			this.themeListener = apply;
		}
	}
};

/**
 * A fullscreen toggle that expands the map in place.
 *
 * Gadget:MapFullscreen cannot serve either map here: it rebuilds the map in an
 * overlay from getMarkerData(), which keeps only `layer instanceof L.Marker` --
 * every mark on both maps is a circleMarker, so the clone would contain the
 * labels and nothing else. Expanding the live map also keeps the atlas tier
 * logic working, which a static clone would not.
 */
/**
 * @param {string} [position]  Leaflet corner, default 'topright'. The infobox
 *   map passes 'topleft': in the narrow column its own controls occupy the
 *   top-right corner, and a control that moves between layouts is worse than
 *   one that is simply somewhere else.
 */
chrome.addFullscreenControl = function ( position ) {
	var self = this;
	var L = this.L;

	var Toggle = L.Control.extend( {
		options: { position: position || 'topright' },
		onAdd: function () {
			var wrap = L.DomUtil.create( 'div', 'leaflet-bar cp-map-fs' );
			var link = L.DomUtil.create( 'a', '', wrap );
			link.href = '#';
			link.title = 'Enter fullscreen';
			link.setAttribute( 'aria-label', 'Enter fullscreen' );
			link.innerHTML = svgIcon( icons.cdxIconFullscreen );
			L.DomEvent.on( link, 'click', function ( e ) {
				L.DomEvent.stop( e );
				self.toggleFullscreen();
			} );
			self.fsLink = link;
			return wrap;
		},
	} );

	this.map.addControl( new Toggle() );

	this.escHandler = function ( e ) {
		if ( e.key === 'Escape' && self.isFullscreen ) {
			self.toggleFullscreen();
		}
	};
	document.addEventListener( 'keydown', this.escHandler );
};

/*
 * The layers glyph, drawn here rather than taken from codexIcons.
 *
 * Every icon this file uses has to be named on Gadgets-definition's codexIcons=
 * list, and a name that is not in the set makes the map throw on load. This one
 * is two paths; widening that line -- and the deploy step that goes with it --
 * buys nothing.
 */
var LAYERS_ICON =
	'<path d="M10 2.6 17.6 7 10 11.4 2.4 7z" fill="currentColor"/>' +
	'<path d="M3 10.4 10 14.5l7-4.1M3 13.5 10 17.6l7-4.1" fill="none" ' +
	'stroke="currentColor" stroke-width="1.4" stroke-linecap="round" ' +
	'stroke-linejoin="round"/>';

/**
 * A button that hides the map's own control block.
 *
 * It exists for a reader whose attraction is underneath the block, so it hides
 * all of it -- leaving the toggle behind still covers the corner and does not
 * answer the complaint.
 *
 * It sits in the Leaflet stack rather than beside the controls, which settles
 * two things at once. It is square, and in the stack it is square among zoom
 * and fullscreen instead of square among pills; and a layers glyph claims no
 * direction, where every arrow claimed one the panel does not travel in -- it
 * does not slide anywhere, it goes away.
 *
 * Deliberately does NOT re-fit: the reader cleared the corner to see what was
 * under it, and moving the map at that moment would undo exactly that.
 */
chrome.addLegendControl = function () {
	var self = this;
	var L = this.L;
	var root = this.el.closest( '.' + this.rootClass ) || this.el;

	var Toggle = L.Control.extend( {
		options: { position: 'topleft' },
		onAdd: function () {
			var wrap = L.DomUtil.create( 'div', 'leaflet-bar cp-map-legend' );
			var link = L.DomUtil.create( 'a', '', wrap );
			link.href = '#';
			link.setAttribute( 'role', 'button' );
			link.innerHTML = svgIcon( LAYERS_ICON );
			var apply = function ( hidden ) {
				wrap.classList.toggle( 'is-off', hidden );
				link.setAttribute( 'aria-pressed', hidden ? 'false' : 'true' );
				link.title = hidden ? 'Show the map key' : 'Hide the map key';
				link.setAttribute( 'aria-label', link.title );
			};
			apply( false );
			L.DomEvent.on( link, 'click', function ( e ) {
				L.DomEvent.stop( e );
				apply( root.toggleAttribute( 'data-legend-hidden' ) );
			} );
			return wrap;
		},
	} );

	this.map.addControl( new Toggle() );
};

/*
 * Fullscreen moves the LIVE map into an overlay attached to document.body.
 *
 * `position: fixed` on the map in place does not work here: an ancestor in the
 * Citizen content wrapper establishes a containing block (a transform/filter is
 * enough), so the "fullscreen" map stayed boxed inside the article column with
 * the sidebar and footer still showing. Re-parenting to body escapes every such
 * ancestor and every stacking context, which is the same conclusion
 * Gadget:MapFullscreen reached.
 *
 * The element is MOVED, not cloned, so the zoom tiers keep working while
 * fullscreen -- and it is put back exactly where it came from on exit.
 */
chrome.buildOverlay = function () {
	if ( this.overlay ) { return; }
	this.overlay = document.createElement( 'div' );
	this.overlay.className = 'cp-map-fs-overlay';
	this.overlay.setAttribute( 'role', 'dialog' );
	this.overlay.setAttribute( 'aria-modal', 'true' );
	this.overlay.setAttribute( 'aria-label', 'Fullscreen map' );
	document.body.appendChild( this.overlay );
};

chrome.toggleFullscreen = function () {
	var self = this;
	var root = this.el.closest( '.' + this.rootClass );
	if ( !root ) { return; }

	this.isFullscreen = !this.isFullscreen;

	if ( this.isFullscreen ) {
		this.buildOverlay();
		// Remember the exact slot so exiting restores the article layout.
		this.homeParent = root.parentNode;
		this.homeNext = root.nextSibling;
		this.overlay.appendChild( root );
		this.overlay.classList.add( 'is-visible' );
		document.body.classList.add( 'cp-map-fs-lock' );
	} else {
		this.overlay.classList.remove( 'is-visible' );
		if ( this.homeParent ) {
			this.homeParent.insertBefore( root, this.homeNext );
		}
		document.body.classList.remove( 'cp-map-fs-lock' );
	}

	root.classList.toggle( 'cp-map-is-fullscreen', this.isFullscreen );

	if ( this.fsLink ) {
		var label = this.isFullscreen ? 'Exit fullscreen' : 'Enter fullscreen';
		this.fsLink.title = label;
		this.fsLink.setAttribute( 'aria-label', label );
		this.fsLink.innerHTML = svgIcon(
			this.isFullscreen ? icons.cdxIconExitFullscreen : icons.cdxIconFullscreen );
	}

	if ( this.onFullscreen ) { this.onFullscreen( this.isFullscreen ); }

	// Re-parenting resizes the container without any window resize event, and
	// Leaflet measures on the frame it is told to. Double rAF so the new layout
	// is committed before it measures, or it reads the old size and the tiles
	// come back short.
	requestAnimationFrame( function () {
		requestAnimationFrame( function () {
			if ( self.destroyed ) { return; }
			self.map.invalidateSize( { animate: false } );
			self.render();
		} );
	} );
};

/** Everything addFullscreenControl() and watchBasemap() attached outside the map. */
chrome.teardownChrome = function () {
	if ( this.escHandler ) { document.removeEventListener( 'keydown', this.escHandler ); }
	if ( this.pointerListener ) { this.el.removeEventListener( 'pointerdown', this.pointerListener, true ); }
	if ( this.themeObserver ) { this.themeObserver.disconnect(); }
	if ( this.themeQuery && this.themeListener && this.themeQuery.removeEventListener ) {
		this.themeQuery.removeEventListener( 'change', this.themeListener );
	}
	document.body.classList.remove( 'cp-map-fs-lock' );
	if ( this.overlay && this.overlay.parentNode ) {
		this.overlay.parentNode.removeChild( this.overlay );
	}
};

/*
 * Facet widths, for both maps' Vue components.
 *
 * A chip resizes when its count appears, goes or gains a digit, and width auto
 * cannot transition. captureWidths() before the DOM update, animateWidths()
 * after: each changed chip is pinned at its old width, carried to its new one
 * by the stylesheet's width transition, and handed back to auto. A timer rather
 * than transitionend, which a background tab never fires.
 *
 * A pinned chip carries data-cp-resizing, so something watching the chips'
 * container can wait for the last frame rather than react to every one.
 */
var RESIZE_MS = 300; // outlasts --transition-duration-medium (250ms)

function captureWidths( chips ) {
	var widths = new Map();
	Array.prototype.forEach.call( chips, function ( chip ) {
		widths.set( chip, chip.getBoundingClientRect().width );
	} );
	return widths;
}

function animateWidths( widths ) {
	// Motion is off under reduced motion and in Citizen's performance mode.
	var reduce = window.matchMedia( '( prefers-reduced-motion: reduce )' ).matches ||
		document.documentElement.classList.contains( 'citizen-feature-performance-mode-clientpref-1' );
	widths.forEach( function ( from, chip ) {
		chip.style.transition = 'none';
		chip.style.width = '';
		var to = chip.getBoundingClientRect().width;
		if ( reduce || !chip.isConnected || Math.abs( to - from ) < 0.5 ) {
			chip.style.transition = '';
			chip.removeAttribute( 'data-cp-resizing' );
			return;
		}
		chip.style.width = from + 'px';
		// Commit the old width while transitions are off.
		chip.getBoundingClientRect();
		chip.style.transition = '';
		chip.style.width = to + 'px';
		chip.setAttribute( 'data-cp-resizing', '' );
		// Read back: the style rounds to three decimals.
		var pinned = chip.style.width;
		setTimeout( function () {
			// A later update may have retargeted it; that one releases itself.
			if ( chip.style.width === pinned ) {
				chip.style.width = '';
				chip.removeAttribute( 'data-cp-resizing' );
			}
		}, RESIZE_MS );
	} );
}

/**
 * Mix the chrome methods into a layer prototype.
 *
 * @param {Object} proto
 */
function install( proto ) {
	for ( var name in chrome ) {
		if ( Object.prototype.hasOwnProperty.call( chrome, name ) ) {
			proto[ name ] = chrome[ name ];
		}
	}
}

module.exports = {
	prefersDark: prefersDark,
	cssVar: cssVar,
	svgIcon: svgIcon,
	squareMarker: squareMarker,
	titleHtml: titleHtml,
	install: install,
	RESIZE_MS: RESIZE_MS,
	captureWidths: captureWidths,
	animateWidths: animateWidths,
};
