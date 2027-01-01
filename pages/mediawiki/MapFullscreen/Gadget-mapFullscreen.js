/**
 * Coasterpedia Fullscreen Map Gadget
 *
 * Adds a fullscreen toggle button to Cargo/Leaflet maps in the infobox.
 * Works with the Citizen skin and MediaWiki's ResourceLoader deferred loading.
 *
 * Install: MediaWiki:Gadget-fullscreenMap.js + MediaWiki:Gadget-fullscreenMap.css
 * Gadget definition:
 *   fullscreenMap [ResourceLoader|package|codexIcons=cdxIconFullscreen,cdxIconExitFullscreen]
 *     | fullscreenMap.js | fullscreenMap.css
 */

( function () {
	'use strict';

	/* -----------------------------------------------------------------------
	 * Icons — loaded from the Codex icon set via the gadget's codexIcons
	 * definition. Each value is a full <path d="..."/> string; we wrap it in
	 * a minimal <svg> matching Codex's standard 20×20 viewBox.
	 * --------------------------------------------------------------------- */

	var icons = require( './icons.json' );

	function makeIcon( pathString ) {
		return '<svg xmlns="http://www.w3.org/2000/svg" width="20" height="20" '
			+ 'viewBox="0 0 20 20" aria-hidden="true">'
			+ pathString
			+ '</svg>';
	}

	var iconExpand   = makeIcon( icons.cdxIconFullscreen );
	var iconCollapse = makeIcon( icons.cdxIconExitFullscreen );

	/* -----------------------------------------------------------------------
	 * Overlay singleton — always in DOM, shown/hidden via classes
	 *
	 * Three states, so the fade has a frame to start from:
	 *   (no classes)                       → display:none
	 *   .cp-map-fs-visible                 → display:flex, opacity:0
	 *   .cp-map-fs-visible.cp-map-fs-open  → opacity:1  (fully open)
	 * --------------------------------------------------------------------- */

	var overlay      = null;
	var overlayInner = null;

	function buildOverlay() {
		if ( overlay ) {
			return;
		}
		overlay = document.createElement( 'div' );
		overlay.id = 'cp-map-overlay';
		overlay.setAttribute( 'role', 'dialog' );
		overlay.setAttribute( 'aria-label', 'Fullscreen map' );
		overlay.setAttribute( 'aria-modal', 'true' );
		overlay.setAttribute( 'tabindex', '-1' );

		overlayInner = document.createElement( 'div' );
		overlayInner.className = 'cp-map-fs-inner';
		overlay.appendChild( overlayInner );

		document.body.appendChild( overlay );
	}

	/* -----------------------------------------------------------------------
	 * Leaflet instance registry
	 *
	 * Monkey-patches L.map so every instance is captured into a WeakMap.
	 * Called immediately and again after a short delay to handle the case
	 * where Cargo loads Leaflet after this gadget runs.
	 * --------------------------------------------------------------------- */

	var mapRegistry = new WeakMap();

	function hookLeaflet() {
		if ( !window.L || !L.map || L.map._cpHooked ) {
			return;
		}
		var original = L.map;
		L.map = function ( id, options ) {
			var map = original.call( this, id, options );
			try {
				mapRegistry.set( map.getContainer(), map );
			} catch ( e ) {}
			return map;
		};
		for ( var key in original ) {
			if ( Object.prototype.hasOwnProperty.call( original, key ) ) {
				L.map[ key ] = original[ key ];
			}
		}
		L.map._cpHooked = true;
	}

	hookLeaflet();
	setTimeout( hookLeaflet, 200 );

	/* -----------------------------------------------------------------------
	 * Helpers
	 * --------------------------------------------------------------------- */

	/* Reads marker data directly from the live Leaflet map instance so that
	 * popup content matches exactly what Cargo rendered on the infobox map. */
	function getMarkerData( sourceMap ) {
		var markers = [];
		sourceMap.eachLayer( function ( layer ) {
			if ( !( layer instanceof L.Marker ) ) {
				return;
			}
			var ll = layer.getLatLng();
			var data = { lat: ll.lat, lon: ll.lng };
			if ( layer.options.icon ) {
				data.icon = layer.options.icon;
			}
			if ( layer._popup ) {
				data.popup = layer._popup.getContent();
			}
			markers.push( data );
		} );
		return markers;
	}

	/* Invalidates the map size then fits to all marker bounds. */
	function forceRefresh( map ) {
		map.invalidateSize( { animate: false } );
		try {
			var bounds = null;
			map.eachLayer( function ( layer ) {
				if ( layer.getBounds ) {
					try {
						var b = layer.getBounds();
						bounds = bounds ? bounds.extend( b ) : b;
					} catch ( e ) {}
				} else if ( layer.getLatLng ) {
					var ll = layer.getLatLng();
					bounds = bounds ? bounds.extend( ll ) : L.latLngBounds( ll, ll );
				}
			} );
			if ( bounds && bounds.isValid() ) {
				map.fitBounds( bounds, { animate: false, padding: [ 40, 40 ] } );
			} else {
				map.setView( map.getCenter(), map.getZoom(), { animate: false } );
			}
		} catch ( e ) {}
	}

	/* -----------------------------------------------------------------------
	 * Fullscreen map lifecycle
	 * --------------------------------------------------------------------- */

	var fsMap = null;

	function openFullscreenMap( mapCanvas, closeBtn ) {
		if ( fsMap ) {
			fsMap.remove();
			fsMap = null;
		}

		var sourceMap = mapRegistry.get( mapCanvas );
		if ( !sourceMap ) {
			return;
		}
		var center  = sourceMap.getCenter();
		var zoom    = sourceMap.getZoom();
		var markers = getMarkerData( sourceMap );

		var tileUrl = '';
		var attribution = '';
		sourceMap.eachLayer( function ( layer ) {
			if ( layer._url ) {
				tileUrl = layer._url;
				attribution = layer.options.attribution || '';
			}
		} );

		overlayInner.innerHTML = '';

		var mapDiv = document.createElement( 'div' );
		mapDiv.style.width  = '100%';
		mapDiv.style.height = '100%';
		overlayInner.appendChild( mapDiv );

		/* Two-step show: make visible first, then add open class on the next
		 * frame so the browser registers the display change before fading in. */
		clearTimeout( closeTimer );
		closeBtn.style.display = '';
		overlay.classList.add( 'cp-map-fs-visible' );
		requestAnimationFrame( function () {
			overlay.classList.add( 'cp-map-fs-open' );
		} );
		overlay.focus();

		/* Only opacity animates, so the container is already its final size.
		 * Double rAF so the display change is laid out before Leaflet measures. */
		requestAnimationFrame( function () {
			requestAnimationFrame( function () {
				fsMap = L.map( mapDiv, {
					center: center,
					zoom:   zoom
				} );

				L.tileLayer( tileUrl, {
					attribution: attribution
				} ).addTo( fsMap );

				markers.forEach( function ( data ) {
					var markerOpts = {};
					if ( data.icon ) {
						markerOpts.icon = data.icon;
					}
					var marker = L.marker( [ data.lat, data.lon ], markerOpts ).addTo( fsMap );
					if ( data.popup ) {
						marker.bindPopup( data.popup );
					}
				} );

				forceRefresh( fsMap );
			} );
		} );
	}

	/* Outlasts --transition-menu (250ms). A timer, not transitionend: Citizen
	 * zeroes transitions under reduced motion and in performance mode, and a
	 * background tab never fires it (DR-007). */
	var CLOSE_DELAY = 300;
	var closeTimer = null;

	function closeFullscreenMap( closeBtn ) {
		closeBtn.style.display = 'none';
		overlay.classList.remove( 'cp-map-fs-open' );

		clearTimeout( closeTimer );
		closeTimer = setTimeout( function () {
			overlay.classList.remove( 'cp-map-fs-visible' );

			if ( fsMap ) {
				fsMap.remove();
				fsMap = null;
			}
			overlayInner.innerHTML = '';
		}, CLOSE_DELAY );
	}

	/* -----------------------------------------------------------------------
	 * Per-map button setup
	 * --------------------------------------------------------------------- */

	function attachButton( mapCanvas ) {
		if ( mapCanvas.dataset.cpFsInit ) {
			return;
		}

		/* Only attach once Leaflet has rendered its control corners */
		var controlContainer = mapCanvas.querySelector( '.leaflet-control-container' );
		var corner = controlContainer
			&& controlContainer.querySelector( '.leaflet-top.leaflet-right' );
		if ( !corner ) {
			return;
		}

		mapCanvas.dataset.cpFsInit = '1';

		/* If hookLeaflet lost the race against Cargo, register the map now.
		 * By this point Cargo has definitely initialised Leaflet, so its
		 * jQuery data key is a reliable fallback source for the instance. */
		if ( !mapRegistry.get( mapCanvas ) && window.jQuery ) {
			var existingMap = jQuery( mapCanvas ).data( 'leafletMap' );
			if ( existingMap ) {
				mapRegistry.set( mapCanvas, existingMap );
			}
		}

		/* Infobox expand button — lives inside the Leaflet control corner */
		var btn = document.createElement( 'button' );
		btn.className = 'cp-map-fs-btn';
		btn.type      = 'button';
		btn.title     = 'Enter fullscreen';
		btn.setAttribute( 'aria-label', 'Enter fullscreen' );
		btn.innerHTML = iconExpand;

		var controlWrap = document.createElement( 'div' );
		controlWrap.className = 'leaflet-control cp-map-fs-control';
		controlWrap.appendChild( btn );
		corner.appendChild( controlWrap );

		/* Close button — lives on document.body so it is never covered by the
		 * overlay or Leaflet's map panes, and Leaflet cannot intercept its events */
		var closeBtn = document.createElement( 'button' );
		closeBtn.className = 'cp-map-fs-btn cp-map-fs-close-btn';
		closeBtn.type      = 'button';
		closeBtn.title     = 'Exit fullscreen';
		closeBtn.setAttribute( 'aria-label', 'Exit fullscreen' );
		closeBtn.innerHTML = iconCollapse;
		closeBtn.style.display = 'none';
		document.body.appendChild( closeBtn );

		btn.addEventListener( 'click', function ( e ) {
			e.stopPropagation();
			openFullscreenMap( mapCanvas, closeBtn );
		} );

		closeBtn.addEventListener( 'click', function ( e ) {
			e.stopPropagation();
			closeFullscreenMap( closeBtn );
		} );

		document.addEventListener( 'keydown', function ( e ) {
			if ( e.key === 'Escape' && closeBtn.style.display !== 'none' ) {
				closeFullscreenMap( closeBtn );
			}
		} );
	}

	/* -----------------------------------------------------------------------
	 * Discovery
	 * --------------------------------------------------------------------- */

	function initMaps() {
		document.querySelectorAll( '.mapCanvas' ).forEach( attachButton );
	}

	/* -----------------------------------------------------------------------
	 * Entry point
	 * --------------------------------------------------------------------- */

	mw.hook( 'wikipage.content' ).add( function () {
		buildOverlay();
		initMaps();
		setTimeout( initMaps, 500 );
		setTimeout( initMaps, 2000 );

		var observer = new MutationObserver( function ( mutations ) {
			mutations.forEach( function ( m ) {
				m.addedNodes.forEach( function ( node ) {
					if ( node.nodeType !== 1 ) {
						return;
					}
					if ( ( node.classList && node.classList.contains( 'mapCanvas' ) )
						|| ( node.querySelector && node.querySelector( '.mapCanvas' ) ) ) {
						initMaps();
					}
				} );
			} );
		} );
		observer.observe( document.body, { childList: true, subtree: true } );
	} );

}() );
