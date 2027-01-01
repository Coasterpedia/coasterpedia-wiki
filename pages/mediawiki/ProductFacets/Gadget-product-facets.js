/**
 * Gadget: ProductFacets — click-to-filter for the product installations strip
 * (§5.3). Rows carry their raw values in one data- attribute per facet, so
 * filtering hides markup rather than re-querying. AND across facets, OR within
 * one. The facet names come from the module, never from here.
 */
( function () {
	'use strict';

	var HIDDEN  = 'productFacets-hidden';
	// Stamped rows carry data-facets as a marker, so the selector never has to
	// know the axis names. data-built and data-variant are the pre-axes stamping,
	// kept so cached HTML still filters; drop them once the pages have reparsed.
	var ROWS = 'tr[data-facets], tr[data-built], tr[data-variant]';
	// The only state; the CSS keys off it too.
	var PRESSED = '[aria-pressed="true"]';
	// Cargo's list delimiter. A list-valued column (Class, Product_Variant) is
	// counted per value on the pill side but stamped on the row as the raw
	// joined string, so "Body#Tube" has to answer to the Body pill.
	var DELIM = '#';

	/** First stamped table after the strip. Found by content, not position. */
	function tableFor( strip ) {
		var stamped = ( strip.ownerDocument || document ).querySelectorAll( ROWS );
		for ( var i = 0; i < stamped.length; i++ ) {
			if ( strip.compareDocumentPosition( stamped[ i ] ) &
				Node.DOCUMENT_POSITION_FOLLOWING ) {
				return stamped[ i ].closest( 'table' );
			}
		}
		return null;
	}

	/** Selected values per facet, as { facet: [ value, … ] }. */
	function selection( strip ) {
		var chosen = {};
		strip.querySelectorAll( '.productFacets__pill' + PRESSED ).forEach( function ( pill ) {
			var facet = pill.getAttribute( 'data-facet' );
			if ( !facet ) {
				return;
			}
			( chosen[ facet ] = chosen[ facet ] || [] )
				.push( pill.getAttribute( 'data-value' ) || '' );
		} );
		return chosen;
	}

	/** Every value a row holds on one facet. Empty stays a value: it is what
	 *  the Unrecorded pill selects. The whole attribute is offered first, so a
	 *  plain column that happens to contain the delimiter still matches its own
	 *  pill, which carries the same undivided string. */
	function valuesOf( row, facet ) {
		var raw = row.getAttribute( 'data-' + facet );
		if ( raw === null || raw === '' ) {
			return [ '' ];
		}
		return [ raw ].concat( raw.split( DELIM ).map( function ( value ) {
			return value.trim();
		} ) );
	}

	function apply( strip ) {
		var table = tableFor( strip );
		if ( !table ) {
			mw.log.warn( 'ProductFacets: no stamped installations table found for this ' +
				'strip. Is Module:AttractionsByProduct current?' );
			return;
		}
		var chosen = selection( strip );
		var facets = Object.keys( chosen );

		table.querySelectorAll( ROWS ).forEach( function ( row ) {
			var keep = facets.every( function ( facet ) {
				var values = valuesOf( row, facet );
				return chosen[ facet ].some( function ( value ) {
					return values.indexOf( value ) !== -1;
				} );
			} );
			row.classList.toggle( HIDDEN, !keep );
		} );
	}

	function onClick( event ) {
		var pill = event.target.closest( '.productFacets__pill[data-facet]' );
		if ( !pill ) {
			return;
		}
		var strip = pill.closest( '.productFacets' );
		if ( !strip ) {
			return;
		}
		event.preventDefault();
		pill.setAttribute( 'aria-pressed',
			pill.getAttribute( 'aria-pressed' ) === 'true' ? 'false' : 'true' );
		apply( strip );
	}

	function init( content ) {
		content.querySelectorAll( '.productFacets' ).forEach( function ( strip ) {
			if ( strip.dataset.facetsBound ) {
				return;
			}
			strip.dataset.facetsBound = '1';

			strip.querySelectorAll( '.productFacets__pill[data-facet]' )
				.forEach( function ( pill ) {
					pill.setAttribute( 'role', 'button' );
					pill.setAttribute( 'tabindex', '0' );
					pill.setAttribute( 'aria-pressed', 'false' );
					// The pill stops being a value and starts being a control at
					// exactly this line, so the shape changes here too: square
					// for a thing, round for a state. Removing t-chip is a no-op
					// on pages still cached from before the module emitted it —
					// there the old TemplateStyles keeps supplying the box, and
					// t-facet's hover and selected states outrank it on
					// specificity, so those pages behave correctly until they
					// reparse. Same reparse cycle as the data-built/data-variant
					// fallbacks above.
					pill.classList.remove( 't-chip' );
					pill.classList.add( 't-facet' );
				} );

			strip.addEventListener( 'click', onClick );
			strip.addEventListener( 'keydown', function ( event ) {
				if ( event.key === 'Enter' || event.key === ' ' ) {
					onClick( event );
				}
			} );
		} );
	}

	mw.hook( 'wikipage.content' ).add( function ( $content ) {
		init( $content[ 0 ] || document );
	} );

	// Console handle, for checking the gadget loaded.
	mw.productFacets = { init: init, tableFor: tableFor };
}() );
