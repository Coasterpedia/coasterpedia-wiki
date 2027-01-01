/*
 * attraction-browser-collapse.js  →  MediaWiki:Gadget-attraction-browser-collapse.js
 *
 * A filter group's body grows open and shrinks shut (DR-007 §4.6b). Vue
 * <transition :css="false"> hands these the element; they animate its height
 * in pixels they measure, so it works in Safari and Firefox, which have no
 * interpolate-size and so cannot transition to or from auto.
 *
 * The transition itself is .ab-collapse-run in the stylesheet. Released on a
 * timer rather than transitionend, which a background tab never fires.
 */
'use strict';

var RUN = 'ab-collapse-run';
var MS = 300; // outlasts --transition-duration-medium (250ms)

// Reduced motion, or Citizen's performance mode: nothing to animate.
function motionOff() {
	return window.matchMedia( '( prefers-reduced-motion: reduce )' ).matches ||
		document.documentElement.classList.contains( 'citizen-feature-performance-mode-clientpref-1' );
}

function settle( el, done ) {
	setTimeout( function () {
		el.classList.remove( RUN );
		el.style.blockSize = '';
		el.style.paddingBlock = '';
		done();
	}, MS );
}

function enter( el, done ) {
	if ( motionOff() ) {
		done();
		return;
	}
	el.classList.add( RUN );
	// Border-box under RUN, so the height measured includes the padding it
	// grows into.
	var to = el.scrollHeight;
	el.style.blockSize = '0px';
	el.style.paddingBlock = '0px';
	// Commit the closed size before the open one.
	el.getBoundingClientRect();
	el.style.blockSize = to + 'px';
	el.style.paddingBlock = '';
	settle( el, done );
}

function leave( el, done ) {
	if ( motionOff() ) {
		done();
		return;
	}
	el.style.blockSize = el.getBoundingClientRect().height + 'px';
	el.classList.add( RUN );
	el.getBoundingClientRect();
	el.style.blockSize = '0px';
	el.style.paddingBlock = '0px';
	settle( el, done );
}

module.exports = { enter: enter, leave: leave, MS: MS };
