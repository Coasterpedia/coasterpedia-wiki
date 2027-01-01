/**
 * coord-picker.js — Gadget:CoordPicker
 *
 * Two entry points into one map dialog. The dialog is a separate hidden gadget
 * (CoordPickerDialog), fetched on the first click, so a page that never uses
 * it costs this file and nothing more.
 *
 * 1. A coordinate in an infobox (the corner chip, or a past location's row)
 *    opens a map of it with links out, for every reader. Signed-in editors can
 *    move the pin from there. With JS off, or a modified click, the link still
 *    goes to GeoHack.
 *
 * 2. The Edit links in a park infobox's "missing coordinates" list become
 *    Place buttons, for signed-in editors only. Logged out, or on a page cached
 *    before Module:Infobox/park wrote the picker's payload, they stay Edit
 *    links to the editor.
 *
 * 3. An attraction that park list would name carries a hidden Add coordinates
 *    where its chip would be (Module:Infobox/common setCoordGap). Shown to
 *    someone who can edit the page, it opens the same placing view for that
 *    one attraction; once saved, it becomes the chip.
 */
( function () {
	'use strict';

	const named = mw.user.isNamed ? mw.user.isNamed() : !mw.user.isAnon();
	// Old revisions show old coordinates; moving one of those would overwrite
	// whatever the page says now.
	const canEdit = named && !!mw.config.get( 'wgIsProbablyEditable' ) &&
		mw.config.get( 'wgRevisionId' ) === mw.config.get( 'wgCurRevisionId' );

	function modified( ev ) {
		return ev.button !== 0 || ev.metaKey || ev.ctrlKey || ev.shiftKey || ev.altKey;
	}

	function openDialog( payload, fallbackHref ) {
		mw.loader.using( 'ext.gadget.CoordPickerDialog' ).then( function ( require ) {
			require( 'ext.gadget.CoordPickerDialog' ).open( payload );
		}, function () {
			window.location.href = fallbackHref;
		} );
	}

	// ── 1. Coordinates in an infobox ─────────────────────────────────────────

	const TYPES = [ 'coaster', 'ride', 'slide', 'park' ];

	function kindOf( infobox ) {
		const rule = infobox.querySelector( '.infobox__typeRule' );
		for ( let i = 0; rule && i < TYPES.length; i++ ) {
			if ( rule.classList.contains( 'infobox__typeRule--' + TYPES[ i ] ) ) {
				return TYPES[ i ];
			}
		}
		return 'ride';
	}

	// Module:Coordinates' hidden machine-readable pair, "51.405064; -0.515380".
	function readGeo( link ) {
		const geo = link.querySelector( '.geo' );
		const m = geo && /(-?\d+(?:\.\d+)?)\s*;\s*(-?\d+(?:\.\d+)?)/.exec( geo.textContent );
		return m ? { lat: Number( m[ 1 ] ), lon: Number( m[ 2 ] ) } : null;
	}

	function dms( value, pos, neg ) {
		const abs = Math.abs( value );
		let d = Math.floor( abs );
		let m = Math.floor( ( abs - d ) * 60 );
		let s = Math.round( ( ( abs - d ) * 60 - m ) * 60 );
		if ( s === 60 ) { s = 0; m++; }
		if ( m === 60 ) { m = 0; d++; }
		return d + '°' + m + '′' + s + '″' + ( value < 0 ? neg : pos );
	}

	// After a move: the page shows the new coordinate without a reload, in each
	// of the forms Module:Coordinates wrote, and the link still works without JS.
	function rewriteGeo( link, lat, lon ) {
		const la = lat.toFixed( 6 );
		const lo = lon.toFixed( 6 );
		const set = function ( sel, text ) {
			const el = link.querySelector( sel );
			if ( el ) { el.textContent = text; }
		};
		set( '.geo', la + '; ' + lo );
		set( '.geo-dec', la.replace( '-', '' ) + '°' + ( lat < 0 ? 'S' : 'N' ) + ' ' +
			lo.replace( '-', '' ) + '°' + ( lon < 0 ? 'W' : 'E' ) );
		set( '.geo-dms .latitude', dms( lat, 'N', 'S' ) );
		set( '.geo-dms .longitude', dms( lon, 'E', 'W' ) );
		link.href = link.href.replace( /params=[^&]*/, 'params=' + Math.abs( lat ) + '_' +
			( lat < 0 ? 'S' : 'N' ) + '_' + Math.abs( lon ) + '_' + ( lon < 0 ? 'W' : 'E' ) + '_' );
	}

	function setupCoord( link ) {
		if ( link.hasAttribute( 'data-cpk' ) || !/geohack/.test( link.href ) || !readGeo( link ) ) {
			return;
		}
		link.setAttribute( 'data-cpk', '' );
		link.setAttribute( 'aria-haspopup', 'dialog' );
		link.addEventListener( 'click', function ( ev ) {
			const at = readGeo( link );
			if ( modified( ev ) || !at ) {
				return;
			}
			ev.preventDefault();
			const infobox = link.closest( '.infobox' );
			const inCorner = !!link.closest( '.infobox__indicators' );
			const title = infobox.querySelector( '.infobox__title' );
			const sub = infobox.querySelector( '.infobox__subtitle' );
			const kind = kindOf( infobox );
			// The park the attraction stands in, whose count and map read this
			// coordinate at parse time: the first real link in the subtitle.
			const parkLink = kind !== 'park' && inCorner && sub && sub.querySelector( 'a[title]:not(.new)' );
			const name = title ? title.textContent.trim() : mw.config.get( 'wgTitle' );
			openDialog( {
				chip: {
					page: mw.config.get( 'wgPageName' ).replace( /_/g, ' ' ),
					name: name,
					// A past location's row is about a place the page has left.
					// innerText, not textContent: the park and the place are on
					// separate lines, and those become a comma.
					subtitle: inCorner ? ( sub ? sub.innerText.trim().replace( /\s*\n\s*/g, ', ' ) : '' ) :
						'Former location',
					kind: kind,
					lat: at.lat,
					lon: at.lon,
					canEdit: canEdit
				},
				purge: parkLink ? parkLink.getAttribute( 'title' ) : null,
				onSaved: function ( lat, lon ) {
					rewriteGeo( link, lat, lon );
				}
			}, link.href );
		} );
	}

	// ── 2. The park's "missing coordinates" list ─────────────────────────────

	const PLACED = 'infobox__mapgaps-row--placed';

	// Module:Infobox/park's hidden JSON; see pickerPayload there.
	function payload( details ) {
		const el = details.querySelector( '.infobox__mapgaps-data' );
		if ( !el ) {
			return null;
		}
		try {
			const data = JSON.parse( el.textContent.trim() );
			return data && data.park ? data : null;
		} catch ( e ) {
			mw.log.error( 'CoordPicker: could not parse the payload', e );
			return null;
		}
	}

	function readRows( details ) {
		return Array.prototype.map.call(
			details.querySelectorAll( '.infobox__mapgaps-row[data-page]' ),
			function ( li ) {
				const name = li.querySelector( '.infobox__mapgaps-name' );
				const word = li.querySelector( '.infobox__mapgaps-type' );
				return {
					li: li,
					page: li.getAttribute( 'data-page' ),
					kind: li.getAttribute( 'data-kind' ) || 'ride',
					name: name ? name.textContent.trim() : li.getAttribute( 'data-page' ),
					word: word ? word.textContent.trim() : '',
					done: li.classList.contains( PLACED )
				};
			}
		);
	}

	// "7 of 31 attractions are missing coordinates", one fewer. The no-map
	// wording has no number to change; the purge on close corrects it.
	function decrement( details ) {
		const label = details.querySelector( '.infobox__mapgaps-label' );
		const b = label && label.querySelector( 'b' );
		const m = b && /^(\d+) of (\d+)$/.exec( b.textContent.trim() );
		if ( !m ) {
			return;
		}
		const left = Math.max( 0, Number( m[ 1 ] ) - 1 );
		const total = Number( m[ 2 ] );
		if ( left === 0 ) {
			label.textContent = total === 1 ?
				'The attraction here has coordinates' :
				'All ' + total + ' attractions have coordinates';
			return;
		}
		b.textContent = left + ' of ' + total;
		const rest = b.nextSibling;
		if ( rest && rest.nodeType === Node.TEXT_NODE ) {
			rest.textContent = rest.textContent.replace( /\b(is|are) missing/, ( left === 1 ? 'is' : 'are' ) + ' missing' );
		}
	}

	function markPlaced( details, page ) {
		readRows( details ).forEach( function ( r ) {
			if ( r.page !== page || r.done ) {
				return;
			}
			r.li.classList.add( PLACED );
			const slot = r.li.querySelector( '.infobox__mapgaps-edit' );
			if ( slot ) {
				slot.textContent = 'Placed';
			}
			if ( r.kind !== 'park' ) {
				decrement( details );
			}
		} );
	}

	function setup( details ) {
		if ( details.hasAttribute( 'data-cpk' ) ) {
			return;
		}
		const data = payload( details );
		if ( !data ) {
			return;
		}
		details.setAttribute( 'data-cpk', '' );
		const savedPins = [];

		const hint = details.querySelector( '.infobox__mapgaps-hint' );
		if ( hint ) {
			hint.textContent = 'Click Place beside each one and put it on a satellite map. ' +
				'Street View in Google Maps can help tell which is which.';
		}

		readRows( details ).forEach( function ( r, i ) {
			const link = r.li.querySelector( '.infobox__mapgaps-edit a' );
			if ( !link ) {
				return;
			}
			link.textContent = 'Place';
			link.setAttribute( 'role', 'button' );
			link.addEventListener( 'click', function ( ev ) {
				// A modified click still means "open the editor".
				if ( modified( ev ) ) {
					return;
				}
				ev.preventDefault();
				openDialog( {
					park: { page: data.park, name: data.name || data.park },
					center: Array.isArray( data.center ) ? data.center : null,
					query: data.query || data.name || data.park,
					placed: Array.isArray( data.placed ) ? data.placed : [],
					savedPins: savedPins,
					rows: readRows( details ).map( function ( row ) {
						return { page: row.page, kind: row.kind, name: row.name, word: row.word, done: row.done };
					} ),
					index: i,
					onSaved: function ( page ) {
						markPlaced( details, page );
					}
				}, link.href );
			} );
		} );
	}

	// ── 3. An attraction's own Add coordinates ───────────────────────────────

	// The park page's picker payload (centre, search, the pins already there),
	// from its parsed HTML, which the parser cache already holds. Null when it
	// has none: all placed, or cached before the module wrote it.
	function readParkPayload( park ) {
		return new mw.Api().get( {
			action: 'parse',
			page: park,
			prop: 'text',
			redirects: 1,
			disablelimitreport: 1,
			formatversion: 2
		} ).then( function ( data ) {
			const doc = new DOMParser().parseFromString( data.parse.text, 'text/html' );
			const details = doc.querySelector( '.infobox__mapgaps' );
			return ( details && payload( details ) ) || { park: data.parse.title };
		} );
	}

	// Saved: the slot becomes the chip Module:Coordinates would have drawn, as
	// far as this script reads one, so it opens the map and can be moved.
	function becomeChip( slot, lat, lon ) {
		const indicator = slot.closest( '.infobox__indicator' );
		const wrap = document.createElement( 'span' );
		wrap.className = 'geo-inline';
		wrap.innerHTML = '<span class="plainlinks nourlexpansion"><a rel="nofollow" class="external text">' +
			'<span class="geo-default"><span class="geo-dec"></span>' +
			'<span style="display:none"> / <span class="geo"></span></span></span></a></span>';
		const link = wrap.querySelector( 'a' );
		link.href = 'https://geohack.toolforge.org/geohack.php?pagename=' +
			encodeURIComponent( mw.config.get( 'wgPageName' ) ) + '&params=';
		rewriteGeo( link, lat, lon );
		slot.replaceWith( wrap );
		if ( indicator ) {
			indicator.classList.remove( 'infobox__indicator--coordgap' );
		}
		setupCoord( link );
	}

	function setupGap( slot ) {
		const indicator = slot.closest( '.infobox__indicator' );
		const link = slot.querySelector( 'a' );
		if ( slot.hasAttribute( 'data-cpk' ) || !indicator || !link ) {
			return;
		}
		slot.setAttribute( 'data-cpk', '' );
		link.setAttribute( 'role', 'button' );
		link.setAttribute( 'aria-haspopup', 'dialog' );
		indicator.classList.remove( 'infobox__indicator--pending' );

		link.addEventListener( 'click', function ( ev ) {
			// A modified click still means "open the editor".
			if ( modified( ev ) ) {
				return;
			}
			ev.preventDefault();
			// As linked, not resolved: the dialog tells this infobox from a
			// second one on the page by its Park link.
			const park = slot.getAttribute( 'data-park' );
			const p = {
				park: { page: park, name: slot.getAttribute( 'data-park-name' ) || park },
				center: null,
				query: slot.getAttribute( 'data-query' ) || park,
				placed: [],
				rows: [ {
					page: slot.getAttribute( 'data-page' ),
					kind: slot.getAttribute( 'data-kind' ) || 'ride',
					name: slot.getAttribute( 'data-name' ),
					word: slot.getAttribute( 'data-word' ) || '',
					done: false
				} ],
				index: 0,
				onSaved: function ( page, lat, lon ) {
					becomeChip( slot, lat, lon );
				}
			};
			// The map waits for this; the dialog opens now. Unread, it searches.
			p.ready = mw.loader.using( 'mediawiki.api' ).then( function () {
				return readParkPayload( park );
			} ).then( function ( data ) {
				if ( Array.isArray( data.center ) ) { p.center = data.center; }
				if ( Array.isArray( data.placed ) ) { p.placed = data.placed; }
				if ( data.query ) { p.query = data.query; }
				// The park page itself, past any redirect, is what to purge.
				p.purge = data.park || null;
			}, function () {} );
			openDialog( p, link.href );
		} );
	}

	mw.hook( 'wikipage.content' ).add( function ( $content ) {
		$content[ 0 ].querySelectorAll( '.infobox .geo-inline a' ).forEach( setupCoord );
		if ( named ) {
			$content[ 0 ].querySelectorAll( '.infobox__mapgaps' ).forEach( setup );
		}
		if ( canEdit ) {
			$content[ 0 ].querySelectorAll( '.infobox__coordgap' ).forEach( setupGap );
		}
	} );
}() );
