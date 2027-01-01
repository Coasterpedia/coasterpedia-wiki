if(navigator.userAgent.indexOf('iPhone') > -1 )
{
    document
      .querySelector("[name=viewport]")
      .setAttribute("content","width=device-width, initial-scale=1, maximum-scale=1");
}

/**
 * Logged-out readers can't edit, and the server refuses VisualEditor's load to
 * them, so a veaction link (the Article Creator, a red link) would open VE on
 * an error. Send them to log in instead; the query comes back afterwards, so
 * the preload and its values survive.
 */
( function () {
	'use strict';

	if ( mw.config.get( 'wgUserName' ) !== null || typeof URLSearchParams !== 'function' ) {
		return;
	}
	var query = new URLSearchParams( location.search );
	if ( !query.has( 'veaction' ) ) {
		return;
	}
	query.delete( 'title' );
	location.replace( mw.config.get( 'wgScript' ) + '?' + new URLSearchParams( {
		title: 'Special:UserLogin',
		returnto: mw.config.get( 'wgPageName' ),
		returntoquery: query.toString(),
		warning: 'exception-nologin-text'
	} ).toString() );
}() );

/**
 * Mark Upload photos as the current page in the main menu, on the image wizard.
 * Citizen marks the links in MediaWiki:Citizen-main-menu.json, but MediaWiki
 * supplies this one ($wgUploadNavigationUrl).
 */
$( function () {
	'use strict';

	var link = document.querySelector( '#t-upload > a' );
	var here = mw.config.get( 'wgArticlePath' ).replace( '$1', function () {
		return mw.config.get( 'wgPageName' );
	} );
	if ( link && decodeURIComponent( link.pathname ) === here ) {
		link.setAttribute( 'aria-current', 'page' );
	}
} );

/**
 * t-segmented: slide the selection between options (Common.css,
 * .t-segmented--sliding). Here rather than in a gadget because the primitive
 * is site-wide: Gadget:Segmented's tabs and the Vue gadgets' aria-pressed
 * groups all get it, by watching the ARIA state instead of anyone's handler.
 *
 * Lazy: a track is wired when a pointer or focus first reaches it, which is
 * always before its selection can change by hand. Until then the option paints
 * the selection itself, so an untouched control costs nothing.
 */
( function () {
	'use strict';

	if ( typeof WeakSet !== 'function' || typeof ResizeObserver !== 'function' ) {
		return;
	}

	var SLIDING = 't-segmented--sliding';
	var wired = new WeakSet();

	var resizer = new ResizeObserver( function ( entries ) {
		entries.forEach( function ( entry ) {
			var track = entry.target.classList.contains( 't-segmented' ) ?
				entry.target : entry.target.parentNode;
			if ( !track || !track.isConnected ) {
				resizer.unobserve( entry.target );
				return;
			}
			place( track, false );
		} );
	} );

	function selectedIn( track ) {
		var options = track.children;
		for ( var i = 0; i < options.length; i++ ) {
			if ( options[ i ].getAttribute( 'aria-pressed' ) === 'true' ||
				options[ i ].getAttribute( 'aria-selected' ) === 'true' ) {
				return options[ i ];
			}
		}
		return null;
	}

	function place( track, animate ) {
		var option = selectedIn( track );
		if ( !option || !track.offsetWidth ) {
			track.classList.remove( SLIDING );
			return;
		}
		var box = track.getBoundingClientRect();
		var rect = option.getBoundingClientRect();
		// Rects carry any ancestor transform (a dialog scaling in); undo it.
		// offsetWidth is whole pixels, so under a pixel apart is no transform.
		var scale = Math.abs( box.width - track.offsetWidth ) < 1 ? 1 :
			box.width / track.offsetWidth;
		var next = {
			'--t-segmented-x': ( rect.left - box.left ) / scale - track.clientLeft,
			'--t-segmented-y': ( rect.top - box.top ) / scale - track.clientTop,
			'--t-segmented-w': rect.width / scale,
			'--t-segmented-h': rect.height / scale
		};
		var style = track.style;
		var fresh = !track.classList.contains( SLIDING );
		var prevY = parseFloat( style.getPropertyValue( '--t-segmented-y' ) );
		// A move to another row of a wrapping track would cut across it diagonally.
		var snap = !animate || fresh || Math.abs( prevY - next[ '--t-segmented-y' ] ) > 1;
		var changed = fresh;

		if ( snap ) {
			style.setProperty( '--t-segmented-duration', '0s' );
		}
		Object.keys( next ).forEach( function ( name ) {
			var value = next[ name ] + 'px';
			if ( style.getPropertyValue( name ) !== value ) {
				style.setProperty( name, value );
				changed = true;
			}
		} );
		track.classList.add( SLIDING );
		if ( snap ) {
			// Resolve the move at 0s before the duration comes back. Unchanged
			// values skip it, so a resize firing mid-slide leaves the slide alone.
			if ( changed ) {
				window.getComputedStyle( track, '::before' ).getPropertyValue( 'transform' );
			}
			style.removeProperty( '--t-segmented-duration' );
		}
	}

	function wire( track ) {
		if ( wired.has( track ) ) {
			return;
		}
		wired.add( track );

		new MutationObserver( function ( records ) {
			// Options added or removed, not text changing inside one.
			var rebuilt = records.some( function ( record ) {
				return record.type === 'childList' && record.target === track;
			} );
			if ( rebuilt ) {
				Array.prototype.forEach.call( track.children, function ( option ) {
					resizer.observe( option );
				} );
			}
			place( track, !rebuilt );
		} ).observe( track, {
			subtree: true,
			childList: true,
			attributes: true,
			attributeFilter: [ 'aria-pressed', 'aria-selected' ]
		} );

		resizer.observe( track );
		Array.prototype.forEach.call( track.children, function ( option ) {
			resizer.observe( option );
		} );
		place( track, false );
	}

	function onReach( event ) {
		var track = event.target.closest && event.target.closest( '.t-segmented' );
		if ( track ) {
			wire( track );
		}
	}

	document.addEventListener( 'pointerover', onReach, { capture: true, passive: true } );
	document.addEventListener( 'focusin', onReach, true );
}() );

/**
 * <details> height animation where the browser has no interpolate-size
 * (Safari, Firefox). Common.css animates ::details-content from 0 to auto,
 * which only Chromium can interpolate; here the height is measured and handed
 * to the same rules as --cp-details-h, then released (DR-007 §4.6a).
 * Chromium returns at the first line and keeps the CSS-only path.
 */
( function () {
	'use strict';

	if ( !window.CSS || CSS.supports( 'interpolate-size', 'allow-keywords' ) ||
		!CSS.supports( 'selector(::details-content)' ) ) {
		return;
	}

	// The surfaces Common.css animates. Keep the two lists together.
	var ANIMATED = '.t-collapsible-card__body, details.infobox, .infobox__collapsible > .infobox__sectionContent, .template-navplate, .template-image-gallery__gapline, .infobox__mapgaps';
	var MS = 300; // outlasts --transition-duration-medium (250ms)

	function motionOff() {
		return window.matchMedia( '( prefers-reduced-motion: reduce )' ).matches ||
			document.documentElement.classList.contains( 'citizen-feature-performance-mode-clientpref-1' );
	}

	// The body's full height, margins included: in the infobox the body is a
	// grid item, so its margin sits inside the ::details-content box.
	function heightOf( body ) {
		var cs = window.getComputedStyle( body );
		return body.getBoundingClientRect().height +
			parseFloat( cs.marginTop ) + parseFloat( cs.marginBottom );
	}

	document.addEventListener( 'click', function ( event ) {
		var summary = event.target.closest && event.target.closest( 'summary' );
		var details = summary && summary.parentElement;
		if ( !details || !details.matches( 'details' ) || !details.matches( ANIMATED ) ||
			summary !== details.firstElementChild || motionOff() ) {
			return;
		}
		// A button inside the summary (the gallery's upload trigger) is its own.
		if ( event.target.closest( 'a, button, input, select, textarea, label' ) ) {
			return;
		}
		var body = details.lastElementChild;
		if ( body === summary ) {
			return;
		}
		event.preventDefault();
		clearTimeout( details.cpDetailsTimer );
		if ( details.open ) {
			details.style.setProperty( '--cp-details-h', heightOf( body ) + 'px' );
			details.getBoundingClientRect();
			details.open = false;
		} else {
			details.style.setProperty( '--cp-details-h', '0px' );
			details.open = true;
			var to = heightOf( body );
			// Commit the closed height before the open one.
			details.getBoundingClientRect();
			details.style.setProperty( '--cp-details-h', to + 'px' );
		}
		details.cpDetailsTimer = setTimeout( function () {
			details.style.removeProperty( '--cp-details-h' );
		}, MS );
	}, true );
}() );

/**
 * Module:Infobox/park's "Find <park> in Google Maps" opens in a new tab, so the
 * list of attractions to fill in stays open beside it. Wikitext cannot set a
 * link's target, and $wgExternalLinkTarget would move every external link.
 */
mw.hook( 'wikipage.content' ).add( function ( $content ) {
	$content.find( '.infobox__mapgaps-find a' ).attr( {
		target: '_blank',
		rel: 'noopener'
	} );
} );

/**
 * Click-only role=button divs that other code wires up: the main page search
 * pill (Citizen's .citizen-search-trigger) and EmbedVideo's "Load video". Their
 * markup has no tabindex, so the keyboard can't reach them. They only work once
 * that code has run, so the tabindex is added here rather than in the markup.
 */
mw.hook( 'wikipage.content' ).add( function ( $content ) {
	$content.find(
		'.citizen-search-trigger[role="button"]:not([tabindex]), ' +
		'.embedvideo-loader[role="button"]:not([tabindex])'
	).each( function () {
		var el = this;
		el.setAttribute( 'tabindex', '0' );
		var figure = el.closest( '.embedvideo' );
		if ( figure ) {
			// When the player arrives: give the frame a name (EmbedVideo sets
			// none) and, if loading it dropped focus to <body>, focus it. The
			// video's title is fetched after load and removed with the loader
			// before the frame goes in, so keep the last one seen.
			var videoTitle = '';
			var observer = new MutationObserver( function () {
				var titleEl = figure.querySelector( '.embedvideo-loader__title' );
				if ( titleEl ) {
					videoTitle = titleEl.textContent.trim();
				}
				var frame = figure.querySelector( 'iframe' );
				if ( !frame ) {
					return;
				}
				observer.disconnect();
				if ( !frame.title ) {
					frame.title = videoTitle || 'Video';
				}
				if ( document.activeElement === document.body ) {
					frame.focus();
				}
			} );
			observer.observe( figure, { childList: true, subtree: true } );
			var known = figure.querySelector( '.embedvideo-loader__title' );
			if ( known ) {
				videoTitle = known.textContent.trim();
			}
		}
		el.addEventListener( 'keydown', function ( ev ) {
			if ( ev.key === 'Enter' || ev.key === ' ' ) {
				ev.preventDefault();
				el.click();
				// EmbedVideo hides the loader behind its privacy notice, which
				// drops focus to <body>. Hand it to the notice's Continue.
				var next = el.parentNode.querySelector( '.embedvideo-privacyNotice__continue' );
				if ( next ) {
					setTimeout( function () {
						if ( next.offsetParent ) {
							next.focus();
						}
					}, 0 );
				}
			}
		} );
	} );
} );

/**
 * Visitor statistics, and the opt-out for them on Coasterpedia:Privacy policy.
 * One cookie, mtm_consent_removed, silences both: Matomo reads it itself before
 * every hit (cookieless or not), and the Cloudflare Web Analytics beacon is only
 * loaded here when it is absent. Cloudflare's own injection is off ("Enable with
 * JS Snippet installation"), or every page would be counted twice. Do Not Track
 * is honoured server-side by Matomo, and here for the beacon.
 *
 * A page Citizen prerenders on hover loads the beacon only once the reader opens
 * it, as LocalSettings.php does for Matomo, or hovering would count a view.
 */
( function () {
	var COOKIE = 'mtm_consent_removed';
	var CF_TOKEN = 'fb51aadf368b4cd89e0a5da4075a8c71';

	function optedOut() {
		return new RegExp( '(?:^|;\\s*)' + COOKIE + '=' ).test( document.cookie );
	}

	function loadBeacon() {
		var beacon = document.createElement( 'script' );
		beacon.type = 'module';
		beacon.src = 'https://static.cloudflareinsights.com/beacon.min.js';
		beacon.setAttribute( 'data-cf-beacon', JSON.stringify( { token: CF_TOKEN } ) );
		document.head.appendChild( beacon );
	}

	// A page cached from before the switch to manual still carries Cloudflare's
	// own copy; loading a second would count the visit twice.
	if ( !optedOut() && navigator.doNotTrack !== '1' &&
		!document.querySelector( 'script[src*="cloudflareinsights.com/beacon"]' )
	) {
		if ( document.prerendering ) {
			document.addEventListener( 'prerenderingchange', loadBeacon, { once: true } );
		} else {
			loadBeacon();
		}
	}

	function analyticsOptOut( box ) {
		var input = document.createElement( 'input' );
		var label = document.createElement( 'label' );
		var status = document.createElement( 'p' );
		input.type = 'checkbox';
		input.id = 'cp-analytics-optout-input';
		label.htmlFor = input.id;
		label.textContent = ' Count my visits in Coasterpedia’s statistics';
		status.setAttribute( 'aria-live', 'polite' );

		function render() {
			var out = optedOut();
			input.checked = !out;
			status.textContent = out ?
				'We aren’t counting your visits in this browser.' :
				'We’re counting your visits.';
		}

		box.textContent = '';
		if ( navigator.doNotTrack === '1' ) {
			box.textContent = 'Your browser asks websites not to track it, so we already don’t count your visits.';
			return;
		}
		label.insertBefore( input, label.firstChild );
		box.appendChild( label );
		box.appendChild( status );
		render();
		input.addEventListener( 'change', function () {
			mw.cookie.set( COOKIE, input.checked ? null : String( Date.now() ), {
				prefix: '',
				// 400 days: the longest any current browser keeps a cookie.
				expires: 400 * 24 * 60 * 60,
				sameSite: 'Lax'
			} );
			render();
		} );
	}

	mw.hook( 'wikipage.content' ).add( function ( $content ) {
		var box = $content.find( '#cp-analytics-optout' )[ 0 ];
		if ( !box ) {
			return;
		}
		mw.loader.using( 'mediawiki.cookie' ).then( function () {
			analyticsOptOut( box );
		} );
	} );
}() );
