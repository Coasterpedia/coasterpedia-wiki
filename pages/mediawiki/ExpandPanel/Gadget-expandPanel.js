/**
 * Expand / collapse for the Main page's "On this day" panel.
 *
 * The panel is clipped to a fixed height and some days run very long, so the
 * open height is measured, never guessed: expand animates to scrollHeight and
 * then releases to `max-height: none`, so nothing is clipped once it settles.
 * Collapse runs the other way from the measured height. The button stays put
 * in the viewport while the panel above it shrinks.
 *
 * Collapse sets the height from JS in the same frame as the scroll that holds
 * the button. The scroll target is arithmetic (start minus what the panel has
 * lost), never a measured offset: iOS reports scroll late and Safari anchors
 * on its own, so a per-frame scrollBy compounds and the page swings hundreds
 * of pixels. Scroll anchoring is off while it runs. Its pace is the section's
 * own computed transition, i.e. the DR-007 tokens.
 *
 * Expand is released on a timer, never transitionend. Keep COLLAPSED in step
 * with Template:Main page/onthisday/styles.css.
 */
$( function () {
	var COLLAPSED = 340;
	// Outlasts --transition-duration-medium (250ms).
	var SETTLE = 300;

	function durationMs( value ) {
		var first = value.split( ',' )[ 0 ];
		return parseFloat( first ) * ( /ms\s*$/.test( first ) ? 1 : 1000 ) || 0;
	}

	// Progress → eased progress for a computed cubic-bezier(); linear otherwise.
	function easing( value ) {
		var m = /cubic-bezier\(\s*([^,]+),\s*([^,]+),\s*([^,]+),\s*([^)]+)\)/.exec( value );
		if ( !m ) {
			return function ( p ) {
				return p;
			};
		}
		var x1 = +m[ 1 ], y1 = +m[ 2 ], x2 = +m[ 3 ], y2 = +m[ 4 ];
		function at( t, a, b ) {
			var u = 1 - t;
			return 3 * u * u * t * a + 3 * u * t * t * b + t * t * t;
		}
		return function ( p ) {
			var lo = 0, hi = 1, t = p;
			for ( var i = 0; i < 20; i++ ) {
				t = ( lo + hi ) / 2;
				if ( at( t, x1, x2 ) < p ) {
					lo = t;
				} else {
					hi = t;
				}
			}
			return at( t, y1, y2 );
		};
	}

	function motionOff() {
		return window.matchMedia( '( prefers-reduced-motion: reduce )' ).matches ||
			document.documentElement.classList.contains( 'citizen-feature-performance-mode-clientpref-1' );
	}

	var card = document.getElementById( 'home-onthisday' );
	var section = card && card.querySelector( '.home-onthisday-section' );
	var expandBtn = card && card.querySelector( '.home-onthisday__expand' );
	if ( !section || !expandBtn ) {
		return;
	}

	// A short day fits under the clip, so there is nothing to expand. Width
	// decides the wrap, so re-check on resize; never while open or animating.
	function checkFit() {
		if ( section.classList.contains( 'expanded' ) || expandBtn.dataset.cpBusy ) {
			return;
		}
		card.classList.toggle( 'home-onthisday--fits', section.scrollHeight <= section.clientHeight + 1 );
	}
	checkFit();
	if ( window.ResizeObserver ) {
		new ResizeObserver( checkFit ).observe( section );
	}

	// Wikitext can't hold a <button>, and without JS this does nothing, so it
	// only becomes one here. Its name is the CSS "Expand"/"Collapse" text.
	section.id = section.id || 'home-onthisday-section';
	expandBtn.setAttribute( 'role', 'button' );
	expandBtn.setAttribute( 'tabindex', '0' );
	expandBtn.setAttribute( 'aria-controls', section.id );
	expandBtn.setAttribute( 'aria-expanded', 'false' );
	$( expandBtn ).children().attr( 'aria-hidden', 'true' );

	$( expandBtn ).on( 'keydown', function ( e ) {
		if ( e.key === 'Enter' || e.key === ' ' ) {
			// Space would otherwise scroll the page.
			e.preventDefault();
			this.click();
		}
	} );

	$( expandBtn ).on( 'click', function () {
		var btn = this;
		if ( btn.dataset.cpBusy ) {
			return;
		}
		var expanding = !btn.classList.contains( 'expanded' );

		btn.classList.toggle( 'expanded', expanding );
		btn.setAttribute( 'aria-expanded', String( expanding ) );

		var root = document.documentElement;
		var startY = window.scrollY;
		var from = section.getBoundingClientRect().height;

		if ( motionOff() ) {
			section.classList.toggle( 'expanded', expanding );
			section.style.maxHeight = '';
			if ( !expanding ) {
				// 'instant': the skin may set smooth scrolling on the root.
				window.scrollTo( { top: startY - ( from - section.getBoundingClientRect().height ), behavior: 'instant' } );
			}
			return;
		}

		btn.dataset.cpBusy = '1';

		if ( expanding ) {
			section.style.maxHeight = section.scrollHeight + 'px';
			setTimeout( function () {
				section.classList.add( 'expanded' );
				section.style.maxHeight = '';
				delete btn.dataset.cpBusy;
			}, SETTLE );
			return;
		}

		var style = getComputedStyle( section );
		var duration = durationMs( style.transitionDuration );
		var ease = easing( style.transitionTimingFunction );
		var start = null;

		root.style.overflowAnchor = 'none';
		section.style.transition = 'none';
		section.style.maxHeight = from + 'px';
		section.classList.remove( 'expanded' );

		// Height and the scroll that holds the button move together, every frame.
		requestAnimationFrame( function step( now ) {
			if ( start === null ) {
				start = now;
			}
			var p = duration ? Math.min( ( now - start ) / duration, 1 ) : 1;
			var height = from + ( COLLAPSED - from ) * ease( p );
			section.style.maxHeight = height + 'px';
			window.scrollTo( { top: startY - ( from - height ), behavior: 'instant' } );
			if ( p < 1 ) {
				requestAnimationFrame( step );
			} else {
				section.style.maxHeight = '';
				section.style.transition = '';
				root.style.overflowAnchor = '';
				delete btn.dataset.cpBusy;
			}
		} );
	} );
} );
