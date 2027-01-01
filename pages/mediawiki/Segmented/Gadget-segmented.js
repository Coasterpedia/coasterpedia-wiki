/**
 * Gadget: Segmented — turns Module:Segmented's stacked panels into a tablist
 * (DR-005). The module emits each panel under its label and no control, so a
 * page without this script reads as sections in order. Here the labels become
 * t-segmented options with tab semantics: roving tabindex, arrow keys, and
 * automatic activation, since every panel is already rendered.
 */
( function () {
	'use strict';

	var READY = 'cp-segmented--ready';
	var serial = 0;
	// One re-select per wired switcher, run when the fragment changes.
	var onHash = [];

	function panelsOf( root ) {
		return Array.prototype.filter.call( root.children, function ( el ) {
			return el.classList.contains( 'cp-segmented__panel' );
		} );
	}

	/** Index of the panel holding the URL fragment's target, or -1. */
	function panelForHash( panels ) {
		var target = null;
		try {
			target = location.hash.length > 1 &&
				document.getElementById( decodeURIComponent( location.hash.slice( 1 ) ) );
		} catch ( e ) {}
		for ( var i = 0; target && i < panels.length; i++ ) {
			if ( panels[ i ].contains( target ) ) {
				return i;
			}
		}
		return -1;
	}

	/**
	 * The empty Module:Segmented slot a data-slot switcher's control goes in:
	 * within the three elements before the root, never past another switcher.
	 */
	function slotFor( root ) {
		if ( !root.hasAttribute( 'data-slot' ) ) {
			return null;
		}
		var el = root.previousElementSibling;
		for ( var hops = 0; el && hops < 3; hops++, el = el.previousElementSibling ) {
			if ( el.classList.contains( 'cp-segmented' ) ) {
				return null;
			}
			var slot = el.classList.contains( 'cp-segmented__slot' ) ? el :
				el.querySelector( '.cp-segmented__slot' );
			if ( slot && !slot.firstChild ) {
				return slot;
			}
		}
		return null;
	}

	function wire( root ) {
		var panels = panelsOf( root );
		// One panel is not a choice: leave it under its label.
		if ( panels.length < 2 || root.classList.contains( READY ) ) {
			return;
		}
		// Minted here, not in Lua: module state does not cross #invokes, so
		// only the page knows how many switchers it holds.
		var base = 'cp-segmented-' + ( ++serial );

		var list = document.createElement( 'div' );
		list.className = 't-segmented cp-segmented__tabs';
		list.setAttribute( 'role', 'tablist' );
		if ( root.dataset.label ) {
			list.setAttribute( 'aria-label', root.dataset.label );
		}

		var tabs = panels.map( function ( panel, i ) {
			var label = panel.querySelector( '.cp-segmented__label' );
			var tab = document.createElement( 'button' );
			tab.type = 'button';
			tab.className = 't-segmented__option';
			tab.id = base + '-tab-' + i;
			tab.setAttribute( 'role', 'tab' );
			tab.textContent = label ? label.textContent.trim() : String( i + 1 );
			panel.id = panel.id || base + '-panel-' + i;
			panel.setAttribute( 'role', 'tabpanel' );
			panel.setAttribute( 'aria-labelledby', tab.id );
			tab.setAttribute( 'aria-controls', panel.id );
			list.appendChild( tab );
			return tab;
		} );

		function select( index, focus ) {
			tabs.forEach( function ( tab, i ) {
				var on = i === index;
				tab.setAttribute( 'aria-selected', on ? 'true' : 'false' );
				tab.tabIndex = on ? 0 : -1;
				panels[ i ].hidden = !on;
			} );
			if ( focus ) {
				tabs[ index ].focus();
			}
		}

		// A reader's own switch, as a Matomo event. A tab opened by the URL
		// fragment is not one.
		function choose( index, focus ) {
			if ( tabs[ index ].getAttribute( 'aria-selected' ) !== 'true' ) {
				( window._paq = window._paq || [] ).push( [ 'trackEvent', 'Segmented tabs',
					'Switch', tabs[ index ].textContent ] );
			}
			select( index, focus );
		}

		list.addEventListener( 'click', function ( event ) {
			var i = tabs.indexOf( event.target.closest( '[role="tab"]' ) );
			if ( i !== -1 ) {
				choose( i, false );
			}
		} );

		list.addEventListener( 'keydown', function ( event ) {
			var current = tabs.indexOf( document.activeElement );
			var last = tabs.length - 1;
			var next;
			switch ( event.key ) {
				case 'ArrowRight': next = current >= last ? 0 : current + 1; break;
				case 'ArrowLeft': next = current <= 0 ? last : current - 1; break;
				case 'Home': next = 0; break;
				case 'End': next = last; break;
				default: return;
			}
			event.preventDefault();
			choose( next, true );
		} );

		var slot = slotFor( root );
		if ( slot ) {
			slot.appendChild( list );
		} else {
			root.insertBefore( list, root.firstChild );
		}
		root.classList.add( READY );

		var fromHash = panelForHash( panels );
		select( fromHash === -1 ? 0 : fromHash, false );
		onHash.push( function () {
			var i = panelForHash( panels );
			if ( i !== -1 ) {
				select( i, false );
			}
		} );
	}

	function init( content ) {
		content.querySelectorAll( '.cp-segmented' ).forEach( wire );
	}

	window.addEventListener( 'hashchange', function () {
		onHash.forEach( function ( fn ) {
			fn();
		} );
	} );

	mw.hook( 'wikipage.content' ).add( function ( $content ) {
		init( $content[ 0 ] || document );
	} );

	// Console handle, for checking the gadget loaded.
	mw.segmented = { init: init };
}() );
