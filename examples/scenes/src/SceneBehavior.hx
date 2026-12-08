import wgf.*;

/**
	A scene's behavior: it makes the scene's 2D layer, and puts shapes and text on it.

	Every actor of a scene hangs under one of its layers, so the scene switches, pauses,
	and draws them together.
**/
class SceneBehavior extends Behavior {
	final layer:Layer2d;

	public function new(scene:Scene) {
		super(scene);
		layer = Layer2d.create();
		scene.addLayer(layer);
	}

	function rect(x:Float, y:Float, width:Float, height:Float, color:Int):Shape2d {
		final shape = Shape2d.create();
		shape.setRectangle(width, height);
		shape.setPivot(0, 0); // placed by its top-left corner
		return place(shape, x, y, color);
	}

	function circle(x:Float, y:Float, radius:Float, color:Int):Shape2d {
		final shape = Shape2d.create();
		shape.setCircle(radius);
		return place(shape, x, y, color);
	}

	function place(shape:Shape2d, x:Float, y:Float, color:Int):Shape2d {
		shape.setColor(color);
		shape.setPosition(x, y, 0);
		shape.setParent(layer);
		return shape;
	}

	/** A line of text in the built-in font (font 0), centered on `x`, `y`. **/
	function label(string:String, x:Float, y:Float, size:Float, color:Int):Text {
		final text = Text.create(0);
		text.setString(string);
		text.setFontSize(size);
		text.setColor(color);
		text.setAlign(TextHalign.CENTER, TextValign.MIDDLE);
		text.setPosition(x, y, 0);
		text.setParent(layer);
		return text;
	}
}
