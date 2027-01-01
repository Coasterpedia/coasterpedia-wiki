/**
 * Gadget: PlaceFilter — sortable headers on every place index
 * (Module:CountryPage: the countries page and the USA's states), plus, where
 * the module renders an empty .cp-placefilter bar, a search box and continent
 * facets that hide the rows that do not match. Without it each index reads
 * A–Z in full, which is correct rather than broken.
 *
 * One order and one filter for every panel on the page: the segmented control
 * picks the arrangement, the headers the order, the filter the subset, so
 * Europe + Coasters is Europe's coaster countries, most first.
 *
 * Nothing animates. Rows appear, go and reorder as the reader acts, which is
 * the change itself; there is no fetch to wait on, so no debounce either.
 */
( function () {
	'use strict';

	var KINDS = [ 'coaster', 'ride', 'slide', 'park' ];

	function childrenWith( el, cls ) {
		return Array.prototype.filter.call( el.children, function ( child ) {
			return child.classList.contains( cls );
		} );
	}

	/** Lower case, accents off, so "sao" finds São Tomé and Príncipe. */
	function fold( s ) {
		return s.normalize( 'NFD' ).replace( /[̀-ͯ]/g, '' ).toLowerCase();
	}

	/**
	 * Matches from the start of any word: "korea" finds both, "land" does not
	 * find Finland. Null for an empty query.
	 */
	function pattern( query ) {
		var q = fold( query.trim() );
		if ( !q ) {
			return null;
		}
		return new RegExp( '(^|[\\s\\-(])' + q.replace( /[.*+?^${}()|[\]\\]/g, '\\$&' ) );
	}

	/** Name plus the link's title, which is the page: "usa" finds United States. */
	function entryOf( row ) {
		var name = row.querySelector( '.cp-country__place-name' );
		var link = name && name.querySelector( 'a' );
		var label = name ? name.textContent.trim() : '';
		var values = {};
		KINDS.forEach( function ( kind ) {
			values[ kind ] = Number( row.getAttribute( 'data-' + kind ) ) || 0;
		} );
		return {
			el: row,
			key: link ? link.getAttribute( 'href' ) : row.textContent,
			link: link,
			name: label,
			values: values,
			text: fold( label + ' ' + ( link && link.title || '' ) ),
			continent: row.getAttribute( 'data-continent' )
		};
	}

	/** One index: its columns, and its rows in their rendered order. */
	function indexOf( el ) {
		var cols = childrenWith( el, 'cp-country__index-col' );
		var rows = [];
		cols.forEach( function ( col ) {
			childrenWith( col, 'cp-country__place' ).forEach( function ( row ) {
				if ( !row.classList.contains( 'cp-country__place--head' ) ) {
					rows.push( entryOf( row ) );
				}
			} );
		} );
		return { el: el, cols: cols, rows: rows };
	}

	/**
	 * Shows the matching rows in the index's current order, split between the
	 * columns as the module splits them -- the first half down the left -- so
	 * a filtered or sorted index still reads down then across.
	 */
	function layout( index, test ) {
		var shown = index.rows.filter( test );
		var half = Math.ceil( shown.length / 2 );
		var first = index.cols[ 0 ];
		var second = index.cols[ 1 ] || first;
		index.rows.forEach( function ( row ) {
			row.el.hidden = true;
		} );
		shown.forEach( function ( row, i ) {
			row.el.hidden = false;
			( i < half ? first : second ).appendChild( row.el );
		} );
		index.rows.forEach( function ( row ) {
			if ( row.el.hidden ) {
				second.appendChild( row.el );
			}
		} );
		if ( second !== first ) {
			second.hidden = shown.length <= half;
		}
		index.el.hidden = shown.length === 0;
		return shown.length;
	}

	function byName( a, b ) {
		return a.name.localeCompare( b.name );
	}

	/**
	 * Names A–Z first, numbers most first: what the reader came to the column
	 * for. A second press reverses. Ties go A–Z, so a run of dashes still reads.
	 */
	function comparator( sort ) {
		var sign = sort.dir === 'asc' ? 1 : -1;
		if ( sort.key === 'name' ) {
			return function ( a, b ) {
				return sign * byName( a, b );
			};
		}
		return function ( a, b ) {
			return sign * ( a.values[ sort.key ] - b.values[ sort.key ] ) || byName( a, b );
		};
	}

	/**
	 * The header cell's text into a button. The sanitiser strips <button>, so
	 * the module renders the cell and this fills it. A number column keeps its
	 * swatch, and the arrow joins it on the line above the word.
	 */
	function sortButton( cell ) {
		var key = cell.getAttribute( 'data-sort' );
		var swatch = cell.querySelector( '.cp-country__swatch' );
		var text = cell.textContent.trim();
		var button = document.createElement( 'button' );
		button.type = 'button';
		button.className = 'cp-country__sort' + ( key === 'name' ? ' cp-country__sort--name' : '' );
		var arrow = document.createElement( 'span' );
		arrow.className = 'cp-country__sort-arrow';
		arrow.setAttribute( 'aria-hidden', 'true' );
		var label = document.createElement( 'span' );
		label.className = 'cp-country__sort-label';
		label.textContent = text;
		if ( key === 'name' ) {
			button.appendChild( label );
			button.appendChild( arrow );
		} else {
			button.appendChild( arrow );
			if ( swatch ) {
				button.appendChild( swatch );
			}
			button.appendChild( label );
		}
		cell.textContent = '';
		cell.appendChild( button );
		return { key: key, text: text, button: button, arrow: arrow };
	}

	function wireSort( root, sort, arrange ) {
		var heads = Array.prototype.map.call(
			root.querySelectorAll( '.cp-country__place--head > [data-sort]' ), sortButton );

		function paint() {
			heads.forEach( function ( head ) {
				var on = head.key === sort.key;
				var words = head.key === 'name' ?
					( sort.dir === 'asc' ? 'A to Z' : 'Z to A' ) :
					( sort.dir === 'asc' ? 'fewest first' : 'most first' );
				head.button.classList.toggle( 'cp-country__sort--on', on );
				head.arrow.textContent = on ? ( sort.dir === 'asc' ? '↑' : '↓' ) : '';
				head.button.setAttribute( 'aria-label', on ?
					head.text + ', sorted ' + words : 'Sort by ' + head.text );
			} );
		}

		heads.forEach( function ( head ) {
			head.button.addEventListener( 'click', function () {
				if ( sort.key === head.key ) {
					sort.dir = sort.dir === 'asc' ? 'desc' : 'asc';
				} else {
					sort.key = head.key;
					sort.dir = head.key === 'name' ? 'asc' : 'desc';
				}
				paint();
				arrange();
			} );
		} );
		paint();
	}

	function wireFilter( bar, indexes, groups, state, arrange ) {
		// Every panel lists the same places; count each once.
		var places = [];
		var seen = {};
		indexes.forEach( function ( index ) {
			index.rows.forEach( function ( row ) {
				if ( !seen[ row.key ] ) {
					seen[ row.key ] = true;
					places.push( row );
				}
			} );
		} );

		var placeholder = bar.getAttribute( 'data-placeholder' ) || 'Find';
		var input = document.createElement( 'input' );
		// type=text, not search: a search field's native chrome differs per
		// browser, and the sanitiser may not pass the appearance reset.
		input.type = 'text';
		input.className = 'cp-placefilter__input';
		input.setAttribute( 'role', 'searchbox' );
		input.setAttribute( 'aria-label', placeholder );
		input.setAttribute( 'autocomplete', 'off' );
		input.setAttribute( 'spellcheck', 'false' );
		input.setAttribute( 'enterkeyhint', 'go' );
		input.placeholder = placeholder;
		var mount = bar.querySelector( '.cp-placefilter__search' );
		( mount || bar ).appendChild( input );

		// Facets from the continent panel's own headings, in its order.
		var facets = [];
		if ( groups.length ) {
			var box = document.createElement( 'div' );
			box.className = 'cp-placefilter__facets';
			box.setAttribute( 'role', 'group' );
			box.setAttribute( 'aria-label', 'Continent' );
			groups.forEach( function ( group ) {
				var label = group.querySelector( '.cp-country__group-label' );
				var button = document.createElement( 'button' );
				button.type = 'button';
				button.className = 't-facet';
				button.setAttribute( 'aria-pressed', 'false' );
				button.appendChild( document.createTextNode(
					( label ? label.textContent : group.getAttribute( 'data-continent' ) ) + ' ' ) );
				var count = document.createElement( 'span' );
				count.className = 't-facet__count';
				button.appendChild( count );
				box.appendChild( button );
				facets.push( { key: group.getAttribute( 'data-continent' ), button: button, count: count } );
			} );
			bar.appendChild( box );
		}

		var status = document.createElement( 'p' );
		status.className = 'cp-placefilter__status';
		status.setAttribute( 'aria-live', 'polite' );
		bar.appendChild( status );

		var matches = [];

		function apply() {
			var re = pattern( input.value );
			var picked = facets.filter( function ( f ) {
				return f.button.getAttribute( 'aria-pressed' ) === 'true';
			} ).map( function ( f ) {
				return f.key;
			} );
			function byText( row ) {
				return !re || re.test( row.text );
			}
			state.test = function ( row ) {
				return byText( row ) && ( !picked.length || picked.indexOf( row.continent ) !== -1 );
			};
			arrange();

			// A facet counts what the search leaves in its continent, whatever
			// else is pressed. One at zero is disabled -- unless pressed, so the
			// reader can always let go of it.
			facets.forEach( function ( f ) {
				var n = places.filter( function ( row ) {
					return row.continent === f.key && byText( row );
				} ).length;
				f.count.textContent = n.toLocaleString();
				f.button.disabled = n === 0 && f.button.getAttribute( 'aria-pressed' ) !== 'true';
			} );

			matches = places.filter( state.test );
			if ( !re && !picked.length ) {
				status.textContent = '';
			} else if ( !matches.length ) {
				status.textContent = re ? 'No matches for “' + input.value.trim() + '”.' : 'No matches.';
			} else {
				status.textContent = matches.length === 1 ? '1 match' :
					matches.length.toLocaleString() + ' matches';
			}
		}

		input.addEventListener( 'input', apply );
		input.addEventListener( 'keydown', function ( event ) {
			if ( event.key === 'Escape' && input.value ) {
				event.preventDefault();
				input.value = '';
				apply();
			} else if ( event.key === 'Enter' && matches.length === 1 && matches[ 0 ].link ) {
				// One place left: that is the one they typed.
				event.preventDefault();
				location.href = matches[ 0 ].link.href;
			}
		} );
		facets.forEach( function ( f ) {
			f.button.addEventListener( 'click', function () {
				f.button.setAttribute( 'aria-pressed',
					f.button.getAttribute( 'aria-pressed' ) === 'true' ? 'false' : 'true' );
				apply();
			} );
		} );

		apply();
	}

	function wire( root ) {
		var indexes = Array.prototype.map.call(
			root.querySelectorAll( '.cp-country__index' ), indexOf );
		var groups = Array.prototype.slice.call( root.querySelectorAll( '.cp-country__group' ) );
		if ( !indexes.length ) {
			return;
		}
		// Rendered A–Z, so the order starts there and nothing moves on load.
		var sort = { key: 'name', dir: 'asc' };
		var state = {
			test: function () {
				return true;
			}
		};

		function arrange() {
			var compare = comparator( sort );
			indexes.forEach( function ( index ) {
				index.rows.sort( compare );
				layout( index, state.test );
			} );
			groups.forEach( function ( group ) {
				var index = group.querySelector( '.cp-country__index' );
				group.hidden = !index || index.hidden;
			} );
		}

		wireSort( root, sort, arrange );
		var bar = root.querySelector( '.cp-placefilter' );
		if ( bar ) {
			wireFilter( bar, indexes, groups, state, arrange );
		}
	}

	function init( scope ) {
		var roots = [];
		Array.prototype.forEach.call( scope.querySelectorAll( '.cp-country__index' ), function ( index ) {
			var root = index.closest( '.cp-country' ) || scope;
			if ( roots.indexOf( root ) === -1 && !root.hasAttribute( 'data-placefilter-ready' ) ) {
				roots.push( root );
			}
		} );
		roots.forEach( function ( root ) {
			root.setAttribute( 'data-placefilter-ready', '1' );
			wire( root );
		} );
	}

	mw.hook( 'wikipage.content' ).add( function ( $content ) {
		init( $content[ 0 ] || document );
	} );
}() );
