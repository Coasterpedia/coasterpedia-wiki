/**
 * Gadget: RideTagFilter — a row of t-facet buttons in #tagSelector on the type
 * guides, one per .guide-card__tag the page uses. Facets combine: Water and
 * Spinning together show only cards that carry both. With none on, every card
 * shows, which is also the no-JS state.
 *
 * Each count is how many cards would show with that facet on as well as the
 * ones already on, so a facet that would leave nothing is disabled rather than
 * leading to an empty page. Order is by total count, fixed at load: facets
 * never reorder under the reader.
 *
 * A section left with no matching card loses its heading too. Nothing
 * animates: cards appearing and going is the change itself.
 * Layout lives in Template:Guide page/shared/styles.css (.guide-filter).
 */
( function () {
	'use strict';

	function tagsOf( card ) {
		return Array.prototype.map.call(
			card.querySelectorAll( '.guide-card__tag' ),
			function ( el ) {
				return el.textContent.trim();
			}
		).filter( Boolean );
	}

	/** The heading wrapper MediaWiki puts directly before each grid, if any. */
	function headingOf( grid ) {
		var prev = grid.previousElementSibling;
		return prev && prev.classList.contains( 'mw-heading' ) ? prev : null;
	}

	function matches( card, selected ) {
		return selected.every( function ( tag ) {
			return card.tags.indexOf( tag ) !== -1;
		} );
	}

	function init( $content ) {
		var root = $content[ 0 ];
		var mount = root && root.querySelector( '#tagSelector' );
		if ( !mount || mount.firstChild ) {
			return;
		}

		var cards = [];
		var grids = Array.prototype.map.call( root.querySelectorAll( '.guide-grid' ), function ( el ) {
			var own = Array.prototype.map.call( el.querySelectorAll( '.guide-card' ), function ( card ) {
				var entry = { el: card, tags: tagsOf( card ) };
				cards.push( entry );
				return entry;
			} );
			return { el: el, heading: headingOf( el ), cards: own };
		} );

		var totals = {};
		cards.forEach( function ( card ) {
			card.tags.forEach( function ( tag ) {
				totals[ tag ] = ( totals[ tag ] || 0 ) + 1;
			} );
		} );
		var tags = Object.keys( totals ).sort( function ( a, b ) {
			return totals[ b ] - totals[ a ] || a.localeCompare( b );
		} );
		if ( !tags.length ) {
			return;
		}

		var selected = [];

		var row = document.createElement( 'div' );
		row.className = 'guide-filter__facets';
		row.setAttribute( 'role', 'group' );
		row.setAttribute( 'aria-label', 'Show ride types that are' );

		var status = document.createElement( 'p' );
		status.className = 'guide-filter__status';
		status.setAttribute( 'role', 'status' );

		var facets = tags.map( function ( tag ) {
			var button = document.createElement( 'button' );
			var count = document.createElement( 'span' );
			button.type = 'button';
			button.className = 't-facet';
			button.setAttribute( 'aria-pressed', 'false' );
			count.className = 't-facet__count';
			button.appendChild( document.createTextNode( tag + ' ' ) );
			button.appendChild( count );
			button.addEventListener( 'click', function () {
				var at = selected.indexOf( tag );
				if ( at === -1 ) {
					selected.push( tag );
				} else {
					selected.splice( at, 1 );
				}
				update();
			} );
			row.appendChild( button );
			return { tag: tag, button: button, count: count };
		} );

		function countWith( extra ) {
			var set = selected.indexOf( extra ) === -1 ? selected.concat( extra ) : selected;
			return cards.filter( function ( card ) {
				return matches( card, set );
			} ).length;
		}

		function update() {
			var shown = 0;
			grids.forEach( function ( grid ) {
				var any = false;
				grid.cards.forEach( function ( card ) {
					var show = matches( card, selected );
					card.el.style.display = show ? '' : 'none';
					any = any || show;
					shown += show ? 1 : 0;
				} );
				// Not the hidden attribute: the cards and grid set their own display.
				grid.el.style.display = any ? '' : 'none';
				if ( grid.heading ) {
					grid.heading.style.display = any ? '' : 'none';
				}
			} );

			facets.forEach( function ( facet ) {
				var on = selected.indexOf( facet.tag ) !== -1;
				var n = countWith( facet.tag );
				facet.button.setAttribute( 'aria-pressed', String( on ) );
				facet.button.disabled = !on && n === 0;
				facet.count.textContent = String( n );
			} );

			status.textContent = selected.length ?
				'Showing ' + shown + ' of ' + cards.length + ' ride types' :
				'Showing all ' + cards.length + ' ride types';
		}

		mount.className = 'guide-filter';
		mount.appendChild( row );
		mount.appendChild( status );
		update();
	}

	mw.hook( 'wikipage.content' ).add( init );
}() );
