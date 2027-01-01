<template>
	<button
		type="button"
		class="iw-option"
		:class="{ 'iw-option--selected': selected }"
		:aria-pressed="selected ? 'true' : 'false'"
		@click="$emit( 'select' )"
	>
		<span class="iw-option__label">{{ label }}</span>
		<span v-if="description" class="iw-option__desc">{{ description }}</span>
	</button>
</template>

<script>
// A clickable selector card (prototype style) — the modern replacement for
// Codex radios in the choice UIs (type / source / licence). Single-select is
// handled by the parent tracking `selected`.
const { defineComponent } = require( 'vue' );
module.exports = exports = defineComponent( {
	name: 'ImageWizardOption',
	props: {
		label:       { type: String, required: true },
		description: { type: String, default: '' },
		selected:    { type: Boolean, default: false }
	},
	emits: [ 'select' ]
} );
</script>
