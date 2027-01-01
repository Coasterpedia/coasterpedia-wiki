<template>
	<div class="ab-result-row" :class="{ 'ab-result-row--defunct': item.isDefunct }">

		<!-- Image column. Always rendered, never collapsed: that is what keeps
		     the title, year and stats at a constant x down the list, and the
		     year is the field readers scan. Four rows in five have no photo, so
		     the empty state is a placeholder rather than a blank gutter. See
		     DR-001's "lead with the constant" amendment for the two trailing
		     layouts that were tried and rejected. -->
		<div class="ab-result-row__img" :class="{ 'ab-result-row__img--no-image': !thumbUrl, 't-photo-placeholder': !thumbUrl }">
			<!-- The title link beside it goes to the same article, so this one
			     is skipped by Tab and screen readers rather than read twice. -->
			<a v-if="thumbUrl" :href="articleUrl" tabindex="-1" aria-hidden="true">
				<img
					:src="thumbUrl"
					alt=""
					loading="lazy"
				/>
			</a>
		</div>

		<!-- One DOM for three layouts, chosen by the list's width, not the
		     viewport's (attraction-browser-styles.css, "Result row"): the card
		     on a phone, a two-line row with stat columns at the default 840px,
		     one line per field when the page is widened. Every stat column
		     renders a cell, empty or not, so the columns line up; the card
		     hides the empty ones. -->
		<div class="ab-result-row__ident">
			<a class="ab-result-row__title" :href="articleUrl">{{ item.name }}</a>
			<div v-if="subtitleText" class="ab-result-row__subtitle">{{ subtitleText }}</div>

			<!-- Provenance: why this row matched at all. "Renamed" and
			     "Relocated" describe the match, not the ride, so they lead the
			     line that spells out the past name or location rather than
			     sitting among the ride's own values as chips. -->
			<div v-if="provenanceFlag || item.formerly" class="ab-result-row__past">
				<span v-if="provenanceFlag" class="ab-result-row__past-flag">{{ provenanceFlag }}</span>{{ provenanceFlag && item.formerly ? ' · ' : '' }}{{ item.formerly }}
			</div>
		</div>

		<span class="ab-result-row__year" :class="{ 'ab-result-row__year--empty': !item.opened }">
			<template v-if="item.opened">{{ item.opened }}</template><span v-else aria-hidden="true">—</span>
		</span>

		<!-- Chips then status. The manufacturer chip, when the config asks for
		     it, is last: it is the one that can be missing. -->
		<div class="ab-result-row__tags">
			<span class="ab-result-row__chips"><span
				v-for="pill in item.pills"
				:key="pill.slug"
				class="t-chip"
				:title="pill.label"
			>{{ pill.label }}</span></span>
			<span class="ab-result-row__status"><span
				class="t-status"
				:class="'t-status--' + ( item.statusGroup || 'ended' )"
			>{{ item.statusLabel }}</span></span>
		</div>

		<div class="ab-result-row__stats">
			<span
				v-for="cell in statCells"
				:key="cell.key"
				class="ab-result-row__stat"
				:class="{ 'ab-result-row__stat--empty': !cell.stat, 'ab-result-row__stat--sorted': cell.key === sortKey }">
				<template v-if="cell.stat">
					<!-- A duelling coaster's range across its tracks, "410–465 m": in a
					     card it leads the figure, in a column it sits small under it,
					     so the figure stays on the line every other row's is on. The
					     value is the largest track's. Each end is structured, so the
					     unit switch converts it; the low end's unit is never shown. -->
					<span
						v-if="cell.stat.low != null"
						class="ab-result-row__stat-low"
					><span
						v-if="cell.stat.convertable"
						class="convertable-length ab-result-row__stat-low-value"
						:data-unit="cell.stat.storedUnit || 'metric'"
						:data-original="measureMarkup( cell.stat.low, cell.stat.unit )"
						v-html="measureMarkup( cell.stat.low, cell.stat.unit )"
					></span><template v-else>{{ cell.stat.low }}</template><span
						aria-hidden="true"
					>–</span><span class="ab-result-row__stat-high"><span
						v-if="cell.stat.convertable"
						class="convertable-length"
						:data-unit="cell.stat.storedUnit || 'metric'"
						:data-original="measureMarkup( cell.stat.value, cell.stat.unit )"
						v-html="measureMarkup( cell.stat.value, cell.stat.unit )"
					></span><template v-else>{{ cell.stat.value }}{{ cell.stat.unit ? ' ' + cell.stat.unit : '' }}</template></span></span>
					<span class="ab-result-row__stat-value"><span
						v-if="cell.stat.convertable"
						class="convertable-length"
						:data-unit="cell.stat.storedUnit || 'metric'"
						:data-original="cell.stat.value + ( cell.stat.unit ? ' ' + cell.stat.unit : '' )"
						v-html="cell.stat.value + ( cell.stat.unit ? ' ' + cell.stat.unit : '' )"
					></span><template v-else>{{ cell.stat.value }}<span
						v-if="cell.stat.unit"
						:class="{ 'ab-result-row__stat-noun': cell.hideUnit }"
					>{{ ' ' + cell.stat.unit }}</span></template></span><span
						v-if="cell.stat.statLabel"
						class="ab-result-row__stat-label"
					>{{ ' ' + cell.stat.statLabel }}</span>
				</template>
				<span v-else aria-hidden="true">—</span>
			</span>
		</div>

	</div>
</template>

<script>
const { defineComponent, computed } = require( 'vue' );
const { thumbUrlFor } = require( './attraction-browser-api.js' );

module.exports = exports = defineComponent( {
	name: 'AbResultRow',

	props: {
		item: { type: Object, required: true },
		// The stat columns the list is showing, in order: { key, hideUnit }.
		// main.vue decides them once for the whole list, so every row has the
		// same cells.
		statColumns: { type: Array, default: () => [] },
		// The sorted column's key, or '' when the sort is not a stat.
		sortKey: { type: String, default: '' },
	},

	setup( props ) {

		// Null for no photo; the column then falls back to the CSS placeholder.
		const thumbUrl = computed( () => thumbUrlFor( props.item.image ) );

		// articleUrl built here rather than in Lua to avoid 25x mw.title.new() calls per page
		const articleUrl = computed( () => mw.util.getUrl( props.item.pageTitle ) );

		const subtitleText = computed( () => {
			const s = props.item.subtitle;
			if ( !s ) return '';
			return s.text || s.simple || '';
		} );

		// Renamed is not gated on isDefunct the way Relocated is: a closed ride
		// found by a name it no longer carries still owes the reader an
		// explanation of why it is in the results. A row can be both.
		const provenanceFlag = computed( () => {
			const renamed   = !!props.item.isRenamedMatch;
			const relocated = !!props.item.isFormerlyMatch && !props.item.isDefunct;
			if ( renamed && relocated ) return 'Renamed and relocated';
			if ( renamed ) return 'Renamed';
			if ( relocated ) return 'Relocated';
			return '';
		} );

		const statCells = computed( () => props.statColumns.map( col => ( {
			key:      col.key,
			hideUnit: !!col.hideUnit,
			stat:     ( props.item.stats || [] ).find( s => s.key === col.key ) || null,
		} ) ) );

		// One end of a range as Gadget:UnitSelect's structured measurement:
		// number and unit in their own spans, so a switch rewrites both and the
		// low end's unit can stay hidden.
		const measureMarkup = ( value, unit ) => '<span class="cp-value">' + mw.html.escape( String( value ) ) + '</span>' +
			( unit ? '<span class="cp-unit">\u00a0' + mw.html.escape( unit ) + '</span>' : '' );

		return { thumbUrl, articleUrl, subtitleText, provenanceFlag, statCells, measureMarkup };
	}
} );
</script>
