/**
 * site-year-track.js
 *
 * A year of monthly figures as a ride's track, and the one ride along it.
 * Pure geometry first (geometry, stats, trainAt), so the node harness can
 * check it; the SVG and the animation after.
 *
 * The ride is the DR-007 exception Alex agreed on 2 December 2026: it runs
 * once, when the track first scrolls into view, for five seconds, slow over
 * crests and fast in dips, with a launch off the station and a brake run.
 * With motion off it never moves: the train waits at the end station.
 * Citizen's global reduced-motion rule can't reach a requestAnimationFrame
 * loop, so motionOff() checks both settings itself, as Common.js does.
 */
'use strict';

var SVG = 'http://www.w3.org/2000/svg';
var DURATION = 5000;
var CAR_GAP = 23; // px along the track between car centres
var CARS = 3;

var MONTHS = [ 'January', 'February', 'March', 'April', 'May', 'June',
	'July', 'August', 'September', 'October', 'November', 'December' ];

/**
 * Ride terms for monthly figures, as Module:SiteYear's stats() works them
 * out. Indexes are 1-based months, to match the Lua and the shared fixture.
 */
function stats( vals ) {
	var height = { value: vals.length ? vals[ 0 ] : 0, index: 1 };
	var total = 0;
	vals.forEach( function ( v, i ) {
		total += v;
		if ( v > height.value ) {
			height = { value: v, index: i + 1 };
		}
	} );
	var drop = { value: 0, from: null };
	for ( var i = 0; i < vals.length - 1; i++ ) {
		var fall = vals[ i ] - vals[ i + 1 ];
		if ( fall > drop.value ) {
			drop = { value: fall, from: i + 1 };
		}
	}
	var hills = [];
	for ( var j = 1; j < vals.length - 1; j++ ) {
		if ( vals[ j ] > vals[ j - 1 ] && vals[ j ] > vals[ j + 1 ] ) {
			hills.push( j + 1 );
		}
	}
	return { height: height, drop: drop, hills: hills, total: total };
}

/**
 * The track for a run of values in a W×H box: a Catmull-Rom curve through
 * one point per month, sampled into a dense polyline, with a station flat at
 * each end. Returns the points, their running length, and the ride's timing.
 */
function geometry( vals, W, H, opt ) {
	opt = opt || {};
	var padX = opt.padX === undefined ? 24 : opt.padX;
	var top = opt.top === undefined ? 64 : opt.top;
	var ground = H - ( opt.bottom === undefined ? 28 : opt.bottom );
	var max = Math.max.apply( null, vals.concat( [ 1 ] ) );
	var station = ( ground - top ) * 0.06;
	// A station flat at each end, long enough to hold the whole train.
	var flat = opt.flat === undefined ? 90 : opt.flat;
	var a = padX + flat + 60, b = W - padX - flat - 60, n = vals.length;
	var xs = vals.map( function ( v, i ) {
		return n === 1 ? ( a + b ) / 2 : a + i * ( b - a ) / ( n - 1 );
	} );
	var ys = vals.map( function ( v ) {
		return ground - station - ( v / max ) * ( ground - top - station );
	} );
	var pts = [ [ padX, ground - station ], [ padX + flat / 2, ground - station ], [ padX + flat, ground - station ] ];
	for ( var i = 0; i < n; i++ ) {
		pts.push( [ xs[ i ], ys[ i ] ] );
	}
	pts.push( [ W - padX - flat, ground - station ], [ W - padX - flat / 2, ground - station ], [ W - padX, ground - station ] );

	var dense = [];
	for ( var j = 0; j < pts.length - 1; j++ ) {
		var p0 = pts[ Math.max( 0, j - 1 ) ], p1 = pts[ j ], p2 = pts[ j + 1 ],
			p3 = pts[ Math.min( pts.length - 1, j + 2 ) ];
		// The stations are straight: a curve through them would sag below
		// the platform next to a steep first or last month.
		var straight = j < 2 || j >= pts.length - 3;
		for ( var s = 0; s < 16; s++ ) {
			var t = s / 16, t2 = t * t, t3 = t2 * t;
			var x = straight ? p1[ 0 ] + ( p2[ 0 ] - p1[ 0 ] ) * t : cr( p0[ 0 ], p1[ 0 ], p2[ 0 ], p3[ 0 ], t, t2, t3 );
			var y = straight ? p1[ 1 ] : cr( p0[ 1 ], p1[ 1 ], p2[ 1 ], p3[ 1 ], t, t2, t3 );
			dense.push( [ x, Math.max( top - 8, Math.min( ground - 4, y ) ) ] );
		}
	}
	dense.push( pts[ pts.length - 1 ] );

	var cum = [ 0 ];
	for ( var q = 1; q < dense.length; q++ ) {
		cum.push( cum[ q - 1 ] + Math.hypot( dense[ q ][ 0 ] - dense[ q - 1 ][ 0 ], dense[ q ][ 1 ] - dense[ q - 1 ][ 1 ] ) );
	}
	var L = cum[ cum.length - 1 ];

	// Time to reach each point: slow over crests, fast in dips, a launch off
	// the station and a brake run into the end.
	var tm = [ 0 ];
	for ( var r = 1; r < dense.length; r++ ) {
		var depth = ( dense[ r ][ 1 ] - top ) / ( ground - top );
		var v = 0.22 + 2.2 * Math.pow( Math.max( 0, depth ), 1.4 );
		var sIn = cum[ r ] / L, sOut = ( L - cum[ r ] ) / L;
		if ( sIn < 0.05 ) {
			v *= 0.3 + 14 * sIn;
		}
		if ( sOut < 0.07 ) {
			v *= 0.12 + 12.5 * sOut;
		}
		tm.push( tm[ r - 1 ] + ( cum[ r ] - cum[ r - 1 ] ) / v );
	}
	var T = tm[ tm.length - 1 ];
	tm = tm.map( function ( x ) {
		return x / T;
	} );

	return { dense: dense, cum: cum, length: L, time: tm, xs: xs, ys: ys, ground: ground, top: top };
}

function cr( p0, p1, p2, p3, t, t2, t3 ) {
	return 0.5 * ( ( 2 * p1 ) + ( -p0 + p2 ) * t + ( 2 * p0 - 5 * p1 + 4 * p2 - p3 ) * t2 +
		( -p0 + 3 * p1 - 3 * p2 + p3 ) * t3 );
}

/** The point and heading (degrees) at distance d along the track. */
function pointAt( g, d ) {
	d = Math.max( 0, Math.min( g.length, d ) );
	var lo = 0, hi = g.cum.length - 1;
	while ( hi - lo > 1 ) {
		var mid = ( lo + hi ) >> 1;
		if ( g.cum[ mid ] <= d ) {
			lo = mid;
		} else {
			hi = mid;
		}
	}
	var seg = g.cum[ hi ] - g.cum[ lo ] || 1;
	var f = ( d - g.cum[ lo ] ) / seg;
	var p = g.dense[ lo ], q = g.dense[ hi ];
	return {
		x: p[ 0 ] + ( q[ 0 ] - p[ 0 ] ) * f,
		y: p[ 1 ] + ( q[ 1 ] - p[ 1 ] ) * f,
		angle: Math.atan2( q[ 1 ] - p[ 1 ], q[ 0 ] - p[ 0 ] ) * 180 / Math.PI
	};
}

/**
 * Where the lead car is, as a distance along the track, at fraction u of the
 * ride's time (0 to 1). The train starts with its last car at the station's
 * start and ends with its lead car at the track's end.
 */
function leadAt( g, u ) {
	var span = CAR_GAP * ( CARS - 1 );
	var lo = 0, hi = g.time.length - 1;
	u = Math.max( 0, Math.min( 1, u ) );
	while ( hi - lo > 1 ) {
		var mid = ( lo + hi ) >> 1;
		if ( g.time[ mid ] <= u ) {
			lo = mid;
		} else {
			hi = mid;
		}
	}
	var dt = g.time[ hi ] - g.time[ lo ] || 1;
	var d = g.cum[ lo ] + ( g.cum[ hi ] - g.cum[ lo ] ) * ( u - g.time[ lo ] ) / dt;
	// Squeeze the run so the whole train fits between the two ends.
	return span + 12 + ( d / g.length ) * ( g.length - span - 24 );
}

function fmt( n ) {
	return Number( n ).toLocaleString( 'en-GB' );
}

function el( name, attrs, parent ) {
	var node = document.createElementNS( SVG, name );
	Object.keys( attrs || {} ).forEach( function ( k ) {
		node.setAttribute( k, attrs[ k ] );
	} );
	if ( parent ) {
		parent.appendChild( node );
	}
	return node;
}

function pathOf( dense ) {
	return 'M ' + dense.map( function ( p ) {
		return p[ 0 ].toFixed( 1 ) + ' ' + p[ 1 ].toFixed( 1 );
	} ).join( ' L ' );
}

function supportsOf( g ) {
	var d = '';
	for ( var k = 3; k < g.dense.length - 2; k += 6 ) {
		d += 'M ' + g.dense[ k ][ 0 ].toFixed( 1 ) + ' ' + ( g.dense[ k ][ 1 ] + 4 ).toFixed( 1 ) + ' V ' + g.ground + ' ';
	}
	return d;
}

/**
 * How each kind of track is built. Colours live in the stylesheet
 * (.sy-track__rail--<look>), as Citizen tokens and --t-type-* fills, so they
 * follow the reader's theme. A type colour only ever appears beside its word;
 * the site's own track is brand green, which names no type.
 */
var LOOKS = {
	site: { width: 5, ties: true, cars: true },
	plain: { width: 5, ties: true, cars: true },
	coaster: { width: 5, ties: true, cars: true },
	ride: { width: 5, ties: true, cars: true },
	slide: { width: 18, ties: false, shine: true, raft: true },
	ghost: { width: 5, dash: '14 10' }
};

/** The lowest the rail runs (its largest y) anywhere between two x positions. */
function railBottom( g, from, to ) {
	return g.dense.reduce( function ( low, p ) {
		return p[ 0 ] >= from && p[ 0 ] <= to ? Math.max( low, p[ 1 ] ) : low;
	}, 0 );
}

/**
 * Where the "Biggest drop" label goes: under the fall from month di (0-based)
 * to the next. If the rail runs through the label there, because the track
 * keeps falling, it slides sideways to the nearest clear spot, or failing that
 * to one just above the ground.
 */
function dropLabelAt( g, di, text ) {
	var x = ( g.xs[ di ] + g.xs[ di + 1 ] ) / 2;
	var floor = g.ground - 10;
	var y = Math.min( floor, Math.max( g.ys[ di ], g.ys[ di + 1 ] ) + 34 );
	// About 7.2 units a character at the label's 15px, plus room either side.
	var half = text.length * 7.2 / 2 + 8;
	var heights = [ y, floor ];
	for ( var h = 0; h < heights.length; h++ ) {
		for ( var step = 0; step <= 300; step += 5 ) {
			for ( var side = -1; side <= 1; side += 2 ) {
				var tx = x + side * step;
				if ( tx - half >= g.dense[ 0 ][ 0 ] && tx + half <= g.dense[ g.dense.length - 1 ][ 0 ] &&
					railBottom( g, tx - half, tx + half ) <= heights[ h ] - 18 ) {
					return { x: tx, y: heights[ h ] };
				}
			}
		}
	}
	return { x: x, y: y };
}

function motionOff() {
	return window.matchMedia( '( prefers-reduced-motion: reduce )' ).matches ||
		document.documentElement.classList.contains( 'citizen-feature-performance-mode-clientpref-1' );
}

/**
 * Draw a track into `mount`. vals are the monthly figures (none for the
 * ghost), look is a LOOKS key, unit names what is counted ("edits").
 * Returns the geometry, so the share card can reuse it.
 */
function draw( mount, vals, look, unit, label ) {
	var W = 1100, H = 360;
	var style = LOOKS[ look ] || LOOKS.site;
	var ghost = look === 'ghost';
	if ( ghost ) {
		vals = [ 2, 3, 6, 3, 4, 8, 5, 4, 7, 5, 3 ];
	}
	var g = geometry( vals, W, H );
	var words = mount.querySelector( '.sy-track__words' );

	var svg = el( 'svg', { viewBox: '0 0 ' + W + ' ' + H, class: 'sy-track__svg' } );
	if ( ghost ) {
		svg.setAttribute( 'aria-hidden', 'true' );
	} else {
		svg.setAttribute( 'role', 'img' );
		svg.setAttribute( 'aria-label', label || ( words && words.textContent ) || '' );
	}
	el( 'line', { x1: 0, y1: g.ground, x2: W, y2: g.ground, class: 'sy-track__ground' }, svg );
	var d = pathOf( g.dense );
	if ( !ghost ) {
		el( 'path', { d: supportsOf( g ), class: 'sy-track__supports' }, svg );
	}
	if ( style.ties ) {
		el( 'path', { d: d, class: 'sy-track__ties' }, svg );
	}
	var rail = el( 'path', {
		d: d, 'stroke-width': style.width,
		class: 'sy-track__rail sy-track__rail--' + ( LOOKS[ look ] ? look : 'site' )
	}, svg );
	if ( style.dash ) {
		rail.setAttribute( 'stroke-dasharray', style.dash );
	}
	if ( style.shine ) {
		el( 'path', { d: d, class: 'sy-track__shine' }, svg );
	}

	if ( ghost ) {
		el( 'text', { x: W / 2, y: 40, 'text-anchor': 'middle', class: 'sy-track__label sy-track__label--quiet' }, svg )
			.textContent = 'Every edit adds a piece of track';
	} else {
		var s = stats( vals );
		var pi = s.height.index - 1;
		el( 'text', { x: g.xs[ pi ].toFixed( 1 ), y: ( g.ys[ pi ] - 30 ).toFixed( 1 ), 'text-anchor': 'middle', class: 'sy-track__label' }, svg )
			.textContent = MONTHS[ pi ] + ': ' + fmt( s.height.value ) + ' ' + unit;
		if ( s.drop.from ) {
			var dropText = 'Biggest drop: ' + fmt( s.drop.value );
			var at = dropLabelAt( g, s.drop.from - 1, dropText );
			el( 'text', {
				x: at.x.toFixed( 1 ),
				y: at.y.toFixed( 1 ),
				'text-anchor': 'middle',
				class: 'sy-track__label sy-track__label--quiet'
			}, svg ).textContent = dropText;
		}
	}

	var train = [];
	if ( style.cars || style.raft ) {
		var count = style.raft ? 1 : CARS;
		for ( var c = 0; c < count; c++ ) {
			var car = el( 'g', { class: 'sy-track__car' }, svg );
			if ( style.raft ) {
				el( 'circle', { cx: 0, cy: -12, r: 10 }, car );
			} else {
				el( 'rect', { x: -10, y: -14, width: 20, height: 11, rx: 3 }, car );
			}
			train.push( car );
		}
	}

	mount.insertBefore( svg, mount.firstChild );
	if ( !ghost ) {
		var months = document.createElement( 'div' );
		months.className = 'sy-track__months';
		months.setAttribute( 'aria-hidden', 'true' );
		vals.forEach( function ( v, i ) {
			var span = document.createElement( 'span' );
			span.textContent = MONTHS[ i ].slice( 0, 3 );
			span.style.left = ( g.xs[ i ] / W * 100 ).toFixed( 2 ) + '%';
			months.appendChild( span );
		} );
		svg.after( months );
	}
	if ( words ) {
		words.classList.add( 't-visually-hidden' );
	}
	mount.classList.add( 'sy-track--drawn' );

	if ( train.length ) {
		ride( mount, g, train );
	}
	return g;
}

function place( g, train, u ) {
	var lead = leadAt( g, u );
	train.forEach( function ( car, i ) {
		var p = pointAt( g, lead - i * CAR_GAP );
		car.setAttribute( 'transform', 'translate(' + p.x.toFixed( 1 ) + ' ' + p.y.toFixed( 1 ) + ') rotate(' + p.angle.toFixed( 1 ) + ')' );
	} );
}

/** The one ride. Starts the first time the track is half in view. */
function ride( mount, g, train ) {
	if ( motionOff() || !( 'IntersectionObserver' in window ) ) {
		place( g, train, 1 );
		return;
	}
	place( g, train, 0 );
	var observer = new IntersectionObserver( function ( entries ) {
		if ( !entries.some( function ( e ) {
			return e.isIntersecting;
		} ) ) {
			return;
		}
		observer.disconnect();
		// Motion may have been switched off since the page loaded.
		if ( motionOff() ) {
			place( g, train, 1 );
			return;
		}
		var start = null;
		function frame( now ) {
			if ( start === null ) {
				start = now;
			}
			var u = Math.min( 1, ( now - start ) / DURATION );
			place( g, train, u );
			if ( u < 1 ) {
				window.requestAnimationFrame( frame );
			}
		}
		window.requestAnimationFrame( frame );
	}, { threshold: 0.5 } );
	observer.observe( mount );
}

module.exports = {
	MONTHS: MONTHS,
	LOOKS: LOOKS,
	stats: stats,
	geometry: geometry,
	dropLabelAt: dropLabelAt,
	pointAt: pointAt,
	leadAt: leadAt,
	pathOf: pathOf,
	draw: draw,
	fmt: fmt,
	motionOff: motionOff
};
