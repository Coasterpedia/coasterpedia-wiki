/**
 * site-year-card.js
 *
 * The "on-ride photo": a 1200×675 PNG of the reader's year to paste into
 * Discord or save. Drawn with the canvas 2D API (not by rasterising the SVG,
 * which taints the canvas in some browsers), on Citizen's own font, from the
 * same track geometry the page uses, in the page's own colours.
 *
 * Copy needs ClipboardItem. Safari only accepts one built from a promise,
 * made inside the click, so the Blob is passed as a promise. Where copying
 * images isn't supported the button is left out and Save stays.
 */
'use strict';

var track = require( './site-year-track.js' );

var W = 1200, H = 675;

// The card wears the page's colours, read from Citizen's tokens where it sits,
// so it matches the reader's theme. Each fallback is Citizen's light value,
// for a browser whose canvas can't take the colour as CSS gives it.
var TOKENS = {
	bg: [ 'var( --color-surface-0 )', '#ffffff' ],
	text: [ 'var( --color-emphasized )', '#000100' ],
	subtle: [ 'var( --color-subtle )', '#1d4600' ],
	rule: [ 'var( --border-color-base )', 'rgba(0, 0, 0, 0.1)' ],
	site: [ 'var( --color-progressive )', '#62b027' ],
	plain: [ 'var( --color-progressive )', '#62b027' ],
	coaster: [ 'var( --t-type-coaster )', '#e73235' ],
	ride: [ 'var( --t-type-ride )', '#f38f1a' ],
	slide: [ 'var( --t-type-slide )', '#3b6db4' ],
	shine: [ 'color-mix( in oklch, var( --t-type-slide ) 55%, white )', '#91aed8' ]
};

function palette( where, ctx ) {
	var probe = document.createElement( 'span' );
	where.appendChild( probe );
	var out = {};
	Object.keys( TOKENS ).forEach( function ( k ) {
		probe.style.color = '';
		probe.style.color = TOKENS[ k ][ 0 ];
		var css = window.getComputedStyle( probe ).color;
		ctx.fillStyle = '#010203';
		ctx.fillStyle = css;
		out[ k ] = ctx.fillStyle === '#010203' ? TOKENS[ k ][ 1 ] : css;
	} );
	probe.remove();
	return out;
}
var NOUNS = { coaster: 'a roller coaster', ride: 'a ride', slide: 'a water slide' };

function fontFamily() {
	return window.getComputedStyle( document.body ).fontFamily || 'sans-serif';
}

function draw( canvas, d ) {
	var ctx = canvas.getContext( '2d' );
	var C = palette( canvas.parentNode || document.body, ctx );
	var font = fontFamily();
	var look = track.LOOKS[ d.type || 'plain' ];
	ctx.fillStyle = C.bg;
	ctx.fillRect( 0, 0, W, H );

	ctx.textBaseline = 'alphabetic';
	ctx.fillStyle = C.text;
	ctx.font = '800 56px ' + font;
	ctx.fillText( d.user + '’s ' + d.year, 48, 100 );

	// The swatch only ever sits beside its word.
	ctx.font = '400 22px ' + font;
	var x = 48;
	if ( d.type ) {
		ctx.fillStyle = C[ d.type ];
		roundRect( ctx, 48, 124, 18, 18, 4 );
		ctx.fill();
		x = 76;
	}
	ctx.fillStyle = C.subtle;
	ctx.fillText( 'My year on Coasterpedia' + ( d.type ? ', as ' + NOUNS[ d.type ] : '' ), x, 141 );

	ctx.font = '400 16px ' + font;
	var tag = 'On-ride photo';
	var tw = ctx.measureText( tag ).width + 24;
	ctx.strokeStyle = C.rule;
	ctx.lineWidth = 1;
	roundRect( ctx, W - 48 - tw, 56, tw, 34, 4 );
	ctx.stroke();
	ctx.fillText( tag, W - 48 - tw + 12, 78 );

	// The track, 1104×270, below the title.
	var g = track.geometry( d.months, 1104, 270, { padX: 8, top: 44, bottom: 6 } );
	ctx.save();
	ctx.translate( 48, 170 );
	ctx.strokeStyle = C.rule;
	ctx.lineWidth = 2;
	ctx.beginPath();
	ctx.moveTo( 0, g.ground );
	ctx.lineTo( 1104, g.ground );
	ctx.stroke();
	ctx.beginPath();
	for ( var k = 3; k < g.dense.length - 2; k += 6 ) {
		ctx.moveTo( g.dense[ k ][ 0 ], g.dense[ k ][ 1 ] + 4 );
		ctx.lineTo( g.dense[ k ][ 0 ], g.ground );
	}
	ctx.stroke();
	var path = new Path2D( track.pathOf( g.dense ) );
	ctx.lineJoin = 'round';
	ctx.lineCap = 'round';
	if ( look.ties ) {
		ctx.setLineDash( [ 2, 8 ] );
		ctx.lineWidth = 12;
		ctx.stroke( path );
		ctx.setLineDash( [] );
	}
	ctx.strokeStyle = C[ d.type || 'plain' ];
	ctx.lineWidth = look.width;
	ctx.stroke( path );
	if ( look.shine ) {
		ctx.strokeStyle = C.shine;
		ctx.lineWidth = 4;
		ctx.stroke( path );
	}
	var s = track.stats( d.months );
	var pi = s.height.index - 1;
	var px = g.xs[ pi ], py = g.ys[ pi ];
	ctx.fillStyle = C.text;
	if ( look.raft ) {
		ctx.beginPath();
		ctx.arc( px, py - 12, 10, 0, Math.PI * 2 );
		ctx.fill();
	} else {
		[ -33, -10, 13 ].forEach( function ( dx ) {
			roundRect( ctx, px + dx, py - 15, 20, 11, 3 );
			ctx.fill();
		} );
	}
	ctx.font = '700 18px ' + font;
	ctx.textAlign = 'center';
	ctx.fillText( 'Peak: ' + track.fmt( s.height.value ) + ' edits in ' + track.MONTHS[ pi ], px, py - 28 );
	ctx.textAlign = 'left';
	ctx.restore();

	// Four numbers, each with its word.
	ctx.strokeStyle = C.rule;
	ctx.beginPath();
	ctx.moveTo( 48, 470 );
	ctx.lineTo( W - 48, 470 );
	ctx.stroke();
	var cells = [
		[ d.edits, d.edits === 1 ? 'edit' : 'edits' ],
		[ d.started, d.started === 1 ? 'article started' : 'articles started' ],
		[ d.photos, d.photos === 1 ? 'photo uploaded' : 'photos uploaded' ],
		[ d.days, d.days === 1 ? 'day on the ride' : 'days on the ride' ]
	];
	var colW = ( W - 96 ) / 4;
	cells.forEach( function ( c, i ) {
		var cx = 48 + i * colW;
		ctx.fillStyle = C.text;
		ctx.font = '800 46px ' + font;
		ctx.fillText( track.fmt( c[ 0 ] ), cx, 530 );
		ctx.fillStyle = C.subtle;
		ctx.font = '400 20px ' + font;
		ctx.fillText( c[ 1 ], cx, 560 );
	} );

	ctx.font = '700 20px ' + font;
	ctx.fillStyle = C.text;
	ctx.fillText( 'Coasterpedia', 48, H - 40 );
	ctx.font = '400 20px ' + font;
	ctx.fillStyle = C.subtle;
	ctx.textAlign = 'right';
	ctx.fillText( 'coasterpedia.net/wiki/Coasterpedia:' + d.year, W - 48, H - 40 );
	ctx.textAlign = 'left';
}

function roundRect( ctx, x, y, w, h, r ) {
	ctx.beginPath();
	ctx.moveTo( x + r, y );
	ctx.arcTo( x + w, y, x + w, y + h, r );
	ctx.arcTo( x + w, y + h, x, y + h, r );
	ctx.arcTo( x, y + h, x, y, r );
	ctx.arcTo( x, y, x + w, y, r );
	ctx.closePath();
}

function blobOf( canvas ) {
	return new Promise( function ( resolve, reject ) {
		canvas.toBlob( function ( b ) {
			if ( b ) {
				resolve( b );
			} else {
				reject( new Error( 'no image' ) );
			}
		}, 'image/png' );
	} );
}

function button( text, primary ) {
	var b = document.createElement( 'button' );
	b.type = 'button';
	b.className = 'sy-button' + ( primary ? ' sy-button--primary' : '' );
	b.textContent = text;
	return b;
}

/** Draw the card into `holder` and add Copy and Save to `buttons`. */
function mount( holder, buttons, d ) {
	var canvas = document.createElement( 'canvas' );
	canvas.width = W;
	canvas.height = H;
	canvas.className = 'sy-photo__canvas';
	canvas.setAttribute( 'role', 'img' );
	canvas.setAttribute( 'aria-label', d.user + '’s ' + d.year + ' on Coasterpedia: ' + track.fmt( d.edits ) + ' edits, ' +
		track.fmt( d.started ) + ' articles started, ' + track.fmt( d.photos ) + ' photos uploaded, ' + track.fmt( d.days ) + ' days on the ride.' );
	holder.appendChild( canvas );
	var ready = document.fonts && document.fonts.ready ? document.fonts.ready : Promise.resolve();
	ready.then( function () {
		draw( canvas, d );
	} );

	var status = document.createElement( 'span' );
	status.className = 'sy-photo__status';
	status.setAttribute( 'aria-live', 'polite' );

	if ( window.ClipboardItem && navigator.clipboard && navigator.clipboard.write ) {
		var copy = button( 'Copy image', true );
		copy.addEventListener( 'click', function () {
			navigator.clipboard.write( [ new window.ClipboardItem( { 'image/png': blobOf( canvas ) } ) ] ).then( function () {
				status.textContent = 'Copied. Paste it wherever you like.';
			}, function () {
				status.textContent = 'Your browser didn’t let us copy it. Save it instead.';
			} );
		} );
		buttons.appendChild( copy );
	}
	var save = button( 'Save as PNG', !buttons.firstChild );
	save.addEventListener( 'click', function () {
		blobOf( canvas ).then( function ( blob ) {
			var a = document.createElement( 'a' );
			a.href = URL.createObjectURL( blob );
			a.download = 'coasterpedia-' + d.year + '-' + d.user.replace( /[^\w-]+/g, '-' ) + '.png';
			document.body.appendChild( a );
			a.click();
			a.remove();
			setTimeout( function () {
				URL.revokeObjectURL( a.href );
			}, 1000 );
		} );
	} );
	buttons.appendChild( save );
	buttons.appendChild( status );
}

module.exports = { mount: mount, draw: draw };
